# Alternatives — if MATE isn't right for you

The recipe in the main README uses **MATE** because it's the most reliable choice on Athena Nix. But two other recipes are documented here in case you have specific needs.

---

## Alternative 1: Openbox + XFCE panel + XFCE desktop

**When to choose this**: You want the lightest possible footprint over slow networks. You don't mind manually launching components in a wrapper script.

**Trade-offs vs MATE**:
- ✅ Slightly faster repaint over high-latency links (Openbox is leaner than marco).
- ✅ Lower memory footprint per session (~50–100 MB less).
- ❌ Window decorations are plain by default — need a custom Openbox theme to look polished.
- ❌ Wrapper script is required; if it breaks, your session breaks.
- ❌ No graceful logout / session save.

**Drop-in file**: [`../nixos/alternatives/openbox-xfce.nix`](../nixos/alternatives/openbox-xfce.nix). Save as `/etc/nixos/xrdp.nix` instead of the MATE one. Set `desktop = "none"` (or leave whatever you have) in Athena's let-block — this recipe brings its own desktop components, no Athena desktop module needed.

---

## Alternative 2: GNOME Remote Desktop (real GNOME session over RDP)

**When to choose this**: You **must** see your existing GNOME session — extensions, layout, the whole thing — and you accept that this path needs ongoing care.

**Trade-offs vs MATE**:
- ✅ It's GNOME. Full GNOME Shell, your wallpaper, your extensions, your everything.
- ✅ Real session sharing — what you see remotely is what someone at the physical console sees (good if you want to "remote into" the same desktop the local user has).
- ❌ **Fragile**: every reboot can re-lock the gnome-keyring, breaking RDP login until you reset it.
- ❌ Requires SDDM auto-login (security trade-off: physical access = unrestricted login).
- ❌ A small systemd user unit must run on every boot to ensure the keyring is in a usable state.
- ❌ Heavier on the server — gnome-shell + mutter compositing.

**Drop-in file**: [`../nixos/alternatives/gnome-remote-desktop.nix`](../nixos/alternatives/gnome-remote-desktop.nix). Read the comments at the top before using.

**Do not** use this for an unattended remote machine you can't physically reach. Use MATE instead.

---

## Why no KDE Plasma alternative?

Athena Nix's KDE module is currently broken because it references Plasma 5 packages (e.g. `pkgs.libsForQt5.xdg-desktop-portal-kde`) which were removed from current nixpkgs after Plasma 5 reached end-of-life.

Until Athena upstream updates that module to Plasma 6 (`pkgs.kdePackages.*`), we can't ship a working KDE recipe here. If you want to patch it yourself:

```nix
# In /etc/nixos/home-manager/desktops/kde/default.nix, swap every
# `pkgs.libsForQt5.foo` for `pkgs.kdePackages.foo`. The package
# names mostly match between Plasma 5 and 6, with these exceptions:
#   libsForQt5.plasma-desktop  →  kdePackages.plasma-desktop
#   libsForQt5.plasma-workspace → kdePackages.plasma-workspace
#   ... etc.
# Also `desktopManager.plasma5` → `desktopManager.plasma6`.
```

A working KDE-Plasma-6 + xrdp config would look very similar to the MATE recipe — just change:
```nix
services.xrdp.defaultWindowManager = "startplasma-x11";
```
…and set `desktop = "kde";` (assuming you've patched the Athena module).

If you get this working, please PR it back here. We'd love to add it.
