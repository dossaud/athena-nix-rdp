# Lessons learned — the long road to native RDP on Athena Nix

This document is the post-mortem for getting native RDP working on Athena OS Nix. It exists so you don't repeat our mistakes.

The TL;DR of the journey: **we tried GNOME, GNOME Shell with xrdp, GNOME Remote Desktop, KDE Plasma, XFCE4 full session, Openbox + XFCE bits, and finally MATE.** Only the last two are reliable on this stack. MATE is the simplest, so it's our recommended default.

Below is each dead end we hit, the error message that led us there, and why the path doesn't work.

---

## 1. GNOME Shell over xrdp doesn't work — period

**What we tried**: Default Athena setup (GNOME Shell 49 + SDDM), add xrdp with `services.xrdp.defaultWindowManager = "gnome-session"`, expect to RDP into the GNOME desktop.

**What happened**: xrdp accepts the connection, X server starts, `gnome-session` launches, the session lives for 10–20 seconds, then **`ERRINFO_LOGOFF_BY_USER`** — clean disconnect, nothing visible on the client. In the logs:

```
libmutter-Message: Running GNOME Shell as a X11 window and compositing manager
libmutter-Message: No seat assigned, running headlessly
libmutter-Message: Created surfaceless renderer without GPU
org.gnome.Shell already exists on bus and --replace not specified
```

…followed by gnome-session bailing out.

**Root cause**: GNOME Shell 49 is a **Wayland-only compositor**. The X11 path was removed in this version. Even when forced via `XDG_SESSION_TYPE=x11`, mutter still spawns its own Xwayland and refuses to act as an X11 window manager on xrdp's existing Xorg display.

**Verdict**: Cannot be fixed in xrdp. The architectural mismatch is final unless GNOME re-adds X11 support (they won't).

---

## 2. GNOME Remote Desktop (GRD) works… *technically*

**What we tried**: Disable xrdp, enable `services.gnome.gnome-remote-desktop.enable = true`, configure with `grdctl rdp set-credentials`, connect from Windows.

**What happened**: After a single hour of fighting, it worked once. Then we rebooted and it broke. Then we got it working again. Then a reboot broke it again. Repeat.

**Three independent root causes** stack on top of each other:

### 2a. libsecret hang on `grdctl rdp set-credentials`

GRD stores credentials in the GNOME keyring via libsecret. On Athena + SDDM with auto-login enabled, the `login` keyring is *locked* because PAM never receives a password to unlock it with (auto-login skips the password prompt entirely).

When `grdctl rdp set-credentials` calls libsecret, libsecret tries to unlock the keyring → sees no default collection → tries to prompt the user via GUI for a new keyring password → there's no GUI session to prompt in → the call **hangs forever** (exit code 124 on `timeout`).

Workaround we tried:
```bash
# Wipe the locked keyring files
rm -f ~/.local/share/keyrings/login.keyring \
      ~/.local/share/keyrings/user.keystore \
      ~/.local/share/keyrings/default
# Start a fresh empty-password keyring
printf "\n" | nohup gnome-keyring-daemon --login &
printf "\n" | nohup gnome-keyring-daemon --start --components=secrets &
# Alias "login" as the default collection
dbus-send --session --print-reply \
  --dest=org.freedesktop.secrets /org/freedesktop/secrets \
  org.freedesktop.Secret.Service.SetAlias string:default \
  objpath:/org/freedesktop/secrets/collection/login
# Now grdctl set-credentials succeeds
grdctl rdp set-credentials shanabuly 'mypassword'
```

This works **until the next reboot**, when the keyring file gets re-created locked and the cycle repeats.

### 2b. `grdctl --system enable` fails on NixOS

We tried switching to GRD's "system mode" (which uses GDM for a proper remote login screen and stores credentials in a flat file at `/var/lib/gnome-remote-desktop/.local/share/gnome-remote-desktop/credentials.ini`, no keyring). That's the right path on a normal distro.

On NixOS:

```
Could not enable system service:
Failed to enable service: GDBus.Error:System.Error.EROFS:
  File /etc/systemd/system/graphical.target.wants/gnome-remote-desktop.service:
  Read-only file system
```

`grdctl --system enable` is hardcoded to call `systemctl enable` which tries to symlink under `/etc/systemd/system/graphical.target.wants/`. On NixOS that path is read-only (managed by the Nix store), so the call fails. Even if the GRD config (`/etc/gnome-remote-desktop/grd.conf`) is otherwise correct, the daemon's internal "enabled" flag never gets set and the RDP listener never starts.

This could be worked around by declaring the unit in NixOS config:
```nix
systemd.services.gnome-remote-desktop = {
  enable = true;
  wantedBy = [ "graphical.target" ];
};
```
…but you'd still need the system to actually have GDM (Athena ships SDDM by default), and we found system mode integration was further hampered by Athena's display-manager wiring.

### 2c. SDDM auto-login doesn't pass PAM the user password

Even with GDM in place and the keyring approach fixed, SDDM's auto-login path doesn't pipe the user's typed password through PAM. So `pam_gnome_keyring.so` never gets a password to unlock the keyring with. The keyring stays locked. We're back to 2a.

**Verdict**: GRD on Athena Nix is **fragile**. It works if you accept either (1) a per-boot keyring reset script or (2) walking to the console to log in manually after every reboot. We documented this path in [`../nixos/alternatives/gnome-remote-desktop.nix`](../nixos/alternatives/gnome-remote-desktop.nix) for stubborn folks but **do not recommend** it for unattended remote machines.

---

## 3. KDE Plasma — Athena's module references dead packages

**What we tried**: `desktop = "kde"` in Athena's `configuration.nix`, `nixos-rebuild switch`.

**What happened**:

```
error: undefined variable 'xdg-desktop-portal-kde'
at /etc/nixos/home-manager/desktops/kde/default.nix:72:9:
    72|         xdg-desktop-portal-kde
      |         ^
```

**Root cause**: Athena's `home-manager/desktops/kde/default.nix` is written against **Plasma 5** packages (`pkgs.libsForQt5.*`). KDE Plasma 5 reached end-of-life in 2024 and has been removed from current nixpkgs (`unstable` channel). Modern Plasma lives at `pkgs.kdePackages.*` (Plasma 6).

**Fix path (not done in this repo)**: patch Athena's KDE module to use `pkgs.kdePackages` instead of `pkgs.libsForQt5`. That's an upstream fix for Athena, not something to bandage here.

**Verdict**: Skip KDE on Athena until they ship a Plasma 6 module.

---

## 4. xfwm4 standalone exits with code 1

**What we tried**: A minimal xrdp launcher that starts `xfwm4 &` then other XFCE components, expecting a working desktop.

**What happened**: xfwm4 starts, runs for ~3 seconds, then exits with code 1. Logs:

```
(xfwm4): xfwm4-WARNING: Failed to connect to session manager:
  SESSION_MANAGER environment variable not defined
```

**Root cause**: In modern XFCE (4.20+), `xfwm4` is no longer designed to run standalone. It **requires** the `SESSION_MANAGER` env var (set only by `xfce4-session`) so it can register itself as a session client and receive shutdown / restart commands. Without it, xfwm4 exits cleanly after a short timeout.

**Verdict**: To use xfwm4 you must use `xfce4-session`. But that brings problem #5.

---

## 5. `xfce4-session` first-run dialog blocks the entire session

**What we tried**: `services.xrdp.defaultWindowManager = "startxfce4"` so xrdp launches the full XFCE session.

**What happened**: Some XFCE components start (`xfsettingsd`, `xfdesktop`, `xfce4-panel`) but `xfwm4` never appears. The session sits at 4 processes forever and eventually times out / logs out at the ~10 second mark.

**Root cause**: On first run with no saved session, `xfce4-session` shows a chooser dialog ("Start new empty session" / "Continue last session" / "Failsafe"). Under xrdp there's nobody to click the buttons. The dialog blocks indefinitely waiting for input. The other XFCE components were started by XDG autostart before the dialog showed up, but `xfwm4` (a registered session client) only starts after the dialog is dismissed.

**Workaround**: Set `AlwaysDisplayChooser=false` in `~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-session.xml` — but xfce4-session **still** ended its session early because no window manager was registered.

**Verdict**: Full XFCE4 session is non-trivial under xrdp. Use Openbox + just the XFCE *components* you want (panel, file manager) instead — see the [Openbox alternative](../nixos/alternatives/openbox-xfce.nix).

---

## 6. ibus crashes every GTK app in the xrdp session

**What we tried**: Run any GTK-3 / GTK-4 application in the RDP session (Openbox, xfwm4, gnome-shell, anything).

**What happened**: Apps log `Obt-Message: Failed to open an Input Method` over and over, often crash or get stuck in initialization loops. Even `openbox` was affected when launched without intervention.

**Root cause**: Athena Nix's system environment sets:
```
GTK_IM_MODULE=ibus
QT_IM_MODULE=ibus
XMODIFIERS=@im=ibus
```
…system-wide. These tell every GTK/Qt application to connect to the **ibus** input method daemon. But `ibus-daemon` is not started in the xrdp session (it's a GNOME thing tied to the local user systemd graphical-session.target). Every app tries to connect to ibus, fails, retries, fails again, and depending on the app, crashes or hangs.

**Fix**: In any xrdp launcher script, before starting the WM:
```bash
unset GTK_IM_MODULE QT_IM_MODULE XMODIFIERS
```

**Note**: With our recommended MATE recipe you don't need to do this manually — `mate-session` handles input methods properly and either starts its own IM or works without one. This bug only bit us on minimal Openbox/standalone-xfwm4 setups.

---

## 7. `pam_loginuid` required = every session fails to authenticate

**What we tried**: First xrdp connection ever on Athena Nix.

**What happened**: After entering correct credentials, the client gets **"User does not exist, or could not be authenticated."**

**Root cause**: Athena's default PAM stack at `/etc/pam.d/xrdp-sesman` includes:
```
session required ... /pam_loginuid.so
```
`pam_loginuid.so` writes to `/proc/self/loginuid` which can only be done by processes with `CAP_AUDIT_CONTROL`. xrdp-sesman runs without this capability when it forks the session, so the call fails, and because the entry is `required`, the entire session fails. xrdp reports it as a generic auth error.

**Fix**: Set `setLoginUid = false` for the xrdp PAM service:
```nix
security.pam.services.xrdp-sesman.setLoginUid = false;
```
This removes the `pam_loginuid.so` line from the generated PAM config and the session can complete.

This is in our recommended [`nixos/xrdp.nix`](../nixos/xrdp.nix). If you ever see "User does not exist, or could not be authenticated" — this is the first thing to check.

---

## 8. Why MATE wins

After all of the above, MATE was the dead-simple answer:

1. **X11-native**: marco (its WM) is a small, fast X11 compositor. No Wayland baggage. No mutter / gnome-shell / DRM-access issues.
2. **Self-contained session**: `mate-session` is one binary that knows how to start `marco`, `mate-panel`, `caja`, `mate-settings-daemon` in the right order. No "first-run dialog" trap, no `SESSION_MANAGER` ceremony — it just starts and runs.
3. **No keyring or libsecret dependency for the session itself**. Apps that *want* the keyring (like Network Manager VPN secrets) can use it; but the WM and core panel don't.
4. **Polite about input methods**: handles missing ibus gracefully, no ibus-crash spiral.
5. **Looks decent out of the box** — classic taskbar + menu + system tray — and picks up the user's GTK theme automatically from `~/.config/gtk-3.0/settings.ini` and `~/.config/dconf/user`. If your previous GNOME desktop had Tokyonight-Dark applied, MATE will use it too.

The only XFCE alternative that's similarly maintenance-free is Openbox + xfce4-panel + xfdesktop, but you have to launch each component manually and you don't get a session manager. We documented it as an alternative anyway because it's lighter than MATE.

---

## Quick reference: the irreducible NixOS knobs for xrdp on Athena

If you're writing your own variant, these three lines are non-negotiable on Athena Nix (regardless of which desktop you pick):

```nix
services.xrdp.enable             = true;
services.xrdp.openFirewall       = true;
security.pam.services.xrdp-sesman.setLoginUid = false;
```

Without #3 you get "User does not exist, or could not be authenticated." Without #1/#2 nothing is listening on port 3389.

And in your xrdp launcher script (if you write one), before starting your window manager:

```bash
unset GTK_IM_MODULE QT_IM_MODULE XMODIFIERS
```

If your launcher script also fights with D-Bus, you may want:

```bash
export XDG_RUNTIME_DIR=/run/user/$(id -u)
[ -S "$XDG_RUNTIME_DIR/bus" ] && export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
```

The full recipes that combine all of this are in `nixos/` and `nixos/alternatives/`.
