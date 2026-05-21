{ config, pkgs, ... }:
let
  # Wrapper launched by xrdp for each session. It explicitly:
  #   1. Sources /etc/profile so the user gets NIX env + PATH.
  #   2. Unsets GTK_IM_MODULE/QT_IM_MODULE/XMODIFIERS — Athena sets these
  #      to "ibus" globally, but ibus-daemon isn't running in xrdp sessions
  #      and the resulting failed-IM-connection loop crashes GTK apps.
  #   3. Sets XDG_RUNTIME_DIR and reuses the user's systemd bus if present
  #      (so dbus-aware apps don't start their own private bus).
  #   4. Starts xfsettingsd (GTK/icon theme application), xfdesktop
  #      (desktop wallpaper + right-click menu), and xfce4-panel
  #      (taskbar) as background processes.
  #   5. exec's openbox as the foreground process — when openbox exits,
  #      the wrapper exits and xrdp ends the session cleanly.
  startScript = pkgs.writeShellScript "xrdp-start-wm" ''
    . /etc/profile

    # Fatal-bug fix: ibus isn't running in xrdp sessions on Athena.
    unset GTK_IM_MODULE QT_IM_MODULE XMODIFIERS

    export XDG_SESSION_TYPE=x11
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 0700 "$XDG_RUNTIME_DIR"
    if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    fi

    ${pkgs.xfce.xfce4-settings}/bin/xfsettingsd --no-daemon &
    ${pkgs.xfce.xfdesktop}/bin/xfdesktop &
    ${pkgs.xfce.xfce4-panel}/bin/xfce4-panel &
    exec ${pkgs.openbox}/bin/openbox
  '';
in
{
  # ---- Alternative xrdp launcher: Openbox + XFCE panel/desktop ----
  #
  # Drop in as /etc/nixos/xrdp.nix INSTEAD of the MATE recipe. Pairs
  # with `desktop = "none"` or any Athena desktop value (this module
  # ships its own session bits via the wrapper above — it ignores
  # whatever desktop Athena thinks is the "primary" one for RDP).

  services.xrdp.enable             = true;
  services.xrdp.openFirewall       = true;
  services.xrdp.defaultWindowManager = "${startScript}";

  security.pam.services.xrdp-sesman.setLoginUid = false;

  services.gnome.gnome-remote-desktop.enable = false;
  services.displayManager.autoLogin.enable   = false;

  environment.systemPackages = with pkgs; [
    openbox
    xfce.xfce4-panel
    xfce.xfdesktop
    xfce.xfce4-settings
    xfce.thunar
    xfce.xfce4-terminal
  ];

  networking.firewall.allowedTCPPorts = [ 3389 ];
}
