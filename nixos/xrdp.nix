{ config, pkgs, ... }:
{
  # ---- Native RDP for Athena OS Nix via xrdp + MATE ----
  #
  # Drop this file in as /etc/nixos/xrdp.nix, add `./xrdp.nix` to your
  # imports in configuration.nix, and switch your desktop to MATE
  # (in Athena's let-block: `desktop = "mate";`).
  #
  # After `nixos-rebuild switch && reboot`, mstsc.exe from Windows
  # connects to your machine's IP on port 3389, you enter your normal
  # Linux username + password, and you get a fresh MATE desktop session.
  #
  # Why this works (and why the obvious alternatives don't), see:
  #   https://github.com/dossaud/athena-nix-rdp/blob/main/docs/lessons-learned.md

  services.xrdp.enable             = true;
  services.xrdp.openFirewall       = true;

  # xrdp launches `mate-session` for each RDP connection. MATE is a clean
  # X11-native desktop; it doesn't trip over Wayland/seat/DRM things the
  # way GNOME Shell does.
  services.xrdp.defaultWindowManager = "mate-session";

  # Make sure nothing else is contending for port 3389 or the GNOME RDP path.
  services.gnome.gnome-remote-desktop.enable = false;
  services.displayManager.autoLogin.enable   = false;

  # Athena's default PAM stack for xrdp-sesman has `pam_loginuid` as
  # `required`. xrdp sessions can't set the kernel loginuid, so every
  # session would fail at the PAM session stage with the confusing error
  # "User does not exist, or could not be authenticated." This setting
  # removes the requirement.
  security.pam.services.xrdp-sesman.setLoginUid = false;

  # Belt-and-braces: explicit firewall rule. `openFirewall = true` above
  # already does this on most setups but this line guarantees it.
  networking.firewall.allowedTCPPorts = [ 3389 ];
}
