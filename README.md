# Native RDP on Athena OS Nix

Connect to your **Athena OS Nix** desktop from Windows (or Mac/Linux) using **native Remote Desktop Protocol** — no VNC, no third-party clients, no headache.

This repo is the result of a long, painful debugging session. Use it to skip straight to a working configuration.

## TL;DR — make it work in 5 minutes

> The winning stack: **xrdp + MATE desktop**. xrdp is the RDP server, MATE is a lightweight X11-native desktop that plays nicely with remote sessions.

### 1. Drop in the xrdp config

Save [`nixos/xrdp.nix`](./nixos/xrdp.nix) as `/etc/nixos/xrdp.nix`:

```nix
{ config, pkgs, ... }:
{
  services.xrdp.enable = true;
  services.xrdp.openFirewall = true;
  services.xrdp.defaultWindowManager = "mate-session";

  services.gnome.gnome-remote-desktop.enable = false;
  services.displayManager.autoLogin.enable = false;
  security.pam.services.xrdp-sesman.setLoginUid = false;

  networking.firewall.allowedTCPPorts = [ 3389 ];
}
```

### 2. Switch your desktop to MATE

In `/etc/nixos/configuration.nix`, find the Athena `let`-block and change one line:

```diff
-  desktop = "gnome";
+  desktop = "mate";
```

And make sure the xrdp module is imported (somewhere in `imports = [ ... ]`):

```nix
  imports = [
    ./xrdp.nix
    # ...other imports
  ];
```

### 3. Rebuild and reboot

```bash
sudo nixos-rebuild switch
sudo reboot
```

### 4. Connect from Windows

- Press `Win + R`, type `mstsc`, hit Enter.
- Computer: `<your-machine-ip>`
- Username: your Linux username
- Password: your Linux password
- Click **Connect** → you get a fresh MATE desktop.

Done. **Every reboot, this just works** — no auto-login required, no keyring tricks, no service restarts.

---

## What you get

- 🖥️ Full MATE desktop over RDP — top + bottom panels, application menu, taskbar, clock, system tray.
- 🪟 Marco window manager — proper title bars, drag-to-resize, snap, alt-tab.
- 📁 Caja file manager (the MATE fork of Nautilus).
- ⌨️ Terminal (`mate-terminal`).
- 📋 Clipboard sync between Windows ↔ MATE.
- 🎨 Picks up your GTK theme automatically — set it in `System → Preferences → Appearance`. If you previously used Athena's `Tokyonight-Dark` theme under GNOME, MATE finds it and uses it too.
- 🔒 Each RDP login spawns a **fresh independent MATE session**. No session sharing with the local console. You can have a local user + a separate remote user simultaneously.

## Tested on

| Component | Version |
|---|---|
| Athena OS Nix | `26.05 (Yarara)` |
| NixOS | `26.05pre998534.d233902339c0` (unstable) |
| Kernel | `6.18.31` |
| xrdp | `0.10.6` |
| MATE | `1.28` |

Should work on any recent NixOS + Athena Nix combination. If you hit issues, please file one — see *Troubleshooting* below first.

## Why MATE and not GNOME / KDE / XFCE?

We tried them all. The short version:

| Desktop | Status with xrdp | Why |
|---|---|---|
| **MATE** | ✅ Works perfectly | Pure X11, lightweight, made for this. |
| GNOME Shell 49 | ❌ Cannot work | Wayland-only compositor; refuses to run on xrdp's X server. |
| GNOME Remote Desktop (GRD) | ⚠️ Fragile | Works *in theory* but breaks every reboot due to a locked gnome-keyring under SDDM auto-login. |
| KDE Plasma | ⚠️ Athena module is broken | Athena's KDE module references Plasma 5 packages that are no longer in nixpkgs. |
| XFCE4 (full) | ⚠️ First-run dialog blocks forever | `xfce4-session` shows a session-chooser dialog under xrdp with no UI to dismiss it. |
| Openbox + XFCE panel | ✅ Works | Lightweight alternative — see [`nixos/alternatives/openbox-xfce.nix`](./nixos/alternatives/openbox-xfce.nix). |

For the full post-mortem on every dead end, read [`docs/lessons-learned.md`](./docs/lessons-learned.md). It will save you the hours we spent.

## Connecting from each platform

### Windows
Built-in: `mstsc.exe`. Computer = your machine IP, Username/Password = your Linux login. Accept the self-signed certificate warning the first time.

### macOS
Install [Windows App](https://apps.apple.com/app/windows-app/id1295203466) from the App Store (it's free, despite the name). Add a PC → enter IP/credentials.

### Linux
```bash
# Remmina (GUI)
remmina -c "rdp://username@your-machine-ip"

# xfreerdp (CLI)
xfreerdp /v:your-machine-ip /u:username /cert:ignore
```

### Android / iOS
Microsoft's **RD Client** app — same fields.

## Verifying the install

After `nixos-rebuild switch` and reboot, SSH into the machine and check:

```bash
# xrdp services up
systemctl is-active xrdp xrdp-sesman
# both should print: active

# xrdp listening on 3389
ss -tlnp | grep 3389
# should show:  LISTEN ... *:3389 ... users:(("xrdp",pid=...))

# Window manager launcher points at mate-session
cat $(grep -oE '/nix/store[^ ]*' /etc/xrdp/startwm.sh)
# last line should be: mate-session  (or exec mate-session)
```

After your first RDP login, on the server:
```bash
ps -ef | grep -E "mate-session|marco|mate-panel|caja" | grep -v grep
```
You should see all four running under your username.

## Troubleshooting

### "User does not exist, or could not be authenticated."
xrdp can't talk to PAM. Cause: `pam_loginuid.so` is `required` in the default Athena xrdp PAM stack but xrdp sessions can't set the loginuid. Our `xrdp.nix` already fixes this with `security.pam.services.xrdp-sesman.setLoginUid = false;` — confirm that line is in your file, then `nixos-rebuild switch && systemctl restart xrdp-sesman`.

### Black screen after login
You connected before the xrdp config was active. `sudo systemctl restart xrdp xrdp-sesman` and reconnect.

### "TLS connection refused" / port 3389 closed from outside
Firewall. We set `networking.firewall.allowedTCPPorts = [ 3389 ];` AND `services.xrdp.openFirewall = true;` — both belt-and-braces. Verify:
```bash
nft list ruleset | grep 3389
```

### Apps crash with `Failed to open an Input Method`
You're using a custom xrdp launcher (not ours) that doesn't unset `GTK_IM_MODULE`. The system sets `GTK_IM_MODULE=ibus` globally but `ibus-daemon` isn't running in xrdp sessions, so GTK apps loop and crash. If you're using the MATE recipe in this repo, you're fine — `mate-session` handles input methods properly. If you went off-script with Openbox or another minimal WM, see the Openbox recipe in `nixos/alternatives/`.

### "Connection reset by peer" right after entering credentials
Probably a leftover GRD process holding port 3389. Check:
```bash
ss -tlnp | grep 3389
```
If it says `.gnome-remote-d` instead of `xrdp`, you have GRD enabled — disable it: `services.gnome.gnome-remote-desktop.enable = false;` in your nix config.

### Audio doesn't work
xrdp's pulseaudio module is optional and not configured here. If you want audio, install `xrdp-pulseaudio-installer` or `nixos-options pulseaudio.module-xrdp` — that's a separate dive. Plenty of users live without RDP audio.

## Alternatives

Don't want MATE? Two other working recipes in [`nixos/alternatives/`](./nixos/alternatives/):

- **`openbox-xfce.nix`** — Openbox window manager + XFCE panel + desktop + file manager. Lighter than MATE, very fast over slow networks. The window decorations are plain by default but Openbox accepts custom themes.
- **`gnome-remote-desktop.nix`** — If you absolutely need your real GNOME session shared. Comes with a keyring-prep systemd unit. Read the caveats at the top of the file before using — this path is **not maintenance-free**.

Full discussion: [`docs/alternatives.md`](./docs/alternatives.md).

## Contributing

PRs welcome. If you got this working on a different NixOS distro (vanilla NixOS, NixOS-WSL, etc.), please send the snippet — we can grow this into a multi-distro guide.

File bugs / questions in the Issues tab. Include:
- Your NixOS version (`nixos-version`).
- Your Athena version (`/etc/os-release`).
- The output of the **Verifying the install** commands above.
- The output of `journalctl -u xrdp -u xrdp-sesman --no-pager -n 50`.

## License

MIT — see [LICENSE](./LICENSE). Do whatever you want with this, just don't sue me when it breaks. 😉

## Acknowledgements

- The Athena OS team for shipping a genuinely usable security-focused NixOS spin.
- The xrdp project — battle-tested infrastructure, still going strong.
- The MATE project — graceful classic-desktop continuity for users who don't want to fight their compositor.
