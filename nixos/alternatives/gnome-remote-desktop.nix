{ config, pkgs, ... }:
{
  # ====================================================================
  #  ALTERNATIVE: GNOME Remote Desktop (GRD) — share the live GNOME
  #  session over RDP.
  #
  #  ⚠️  WARNING — FRAGILE PATH ⚠️
  #
  #  This config requires SDDM auto-login because GRD needs an active
  #  GNOME session at all times. Auto-login skips PAM password entry,
  #  so the gnome-keyring login keyring is never properly unlocked,
  #  and GRD's libsecret credential read fails on every fresh boot.
  #
  #  We work around this with the `grd-keyring-prep` systemd user unit
  #  below, which creates an empty-password keyring on first boot. But:
  #
  #   - If you ever interactively log out and back in via SDDM, the
  #     keyring may re-lock and you'll need to re-run the credential
  #     setup commands.
  #   - The keyring being empty-password means saved browser passwords,
  #     WiFi credentials, etc. are stored unencrypted at rest.
  #   - SDDM auto-login means anyone with physical access to the server
  #     gets shanabuly's desktop without typing a password.
  #
  #  Do not use this on an unattended remote machine. Use the MATE
  #  recipe in the parent directory instead.
  #
  #  Only proceed if you absolutely need GNOME-over-RDP and accept the
  #  ongoing maintenance burden.
  #
  #  POST-DEPLOY SETUP (one time, after `nixos-rebuild switch && reboot`):
  #
  #    # 1. SSH in (autologin should have completed by now)
  #    ssh you@your-machine-ip
  #
  #    # 2. Grab the gnome-shell env so grdctl talks to the right bus
  #    GPID=$(pgrep -u $USER -f /gnome-shell-49.4/bin/gnome-shell | head -1)
  #    eval "$(cat /proc/$GPID/environ | tr '\0' '\n' | \
  #              grep -E '^(DBUS_SESSION_BUS_ADDRESS|XDG_RUNTIME_DIR)=' | \
  #              sed 's/^/export /')"
  #
  #    # 3. Generate a TLS cert (GRD requires one, no auto-gen)
  #    mkdir -p ~/.local/share/gnome-remote-desktop
  #    cd ~/.local/share/gnome-remote-desktop
  #    openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 \
  #      -subj '/CN=gnome-remote-desktop' \
  #      -keyout rdp-tls.key -out rdp-tls.crt
  #
  #    # 4. Tell GRD about cert + credentials, enable RDP
  #    grdctl rdp set-tls-cert  ~/.local/share/gnome-remote-desktop/rdp-tls.crt
  #    grdctl rdp set-tls-key   ~/.local/share/gnome-remote-desktop/rdp-tls.key
  #    grdctl rdp set-credentials YOUR_USERNAME 'YOUR_RDP_PASSWORD'
  #    grdctl rdp disable-view-only
  #    grdctl rdp enable
  #
  #    # 5. Restart GRD so it picks up the new credentials
  #    systemctl --user restart gnome-remote-desktop.service
  #
  #    # 6. Verify
  #    ss -tlnp | grep 3389   # should show grd-daemon listening
  #    grdctl status          # Username/Password should show as (hidden)
  #
  #  Now mstsc.exe from Windows → your-machine-ip → those credentials.
  # ====================================================================

  services.xrdp.enable                       = false;
  services.gnome.gnome-remote-desktop.enable = true;

  services.displayManager.autoLogin.enable = true;
  services.displayManager.autoLogin.user   = "REPLACE_ME_WITH_YOUR_USERNAME";

  networking.firewall.allowedTCPPorts = [ 3389 ];

  # On user-systemd start (i.e. when GNOME session comes up via autologin),
  # ensure a keyring file exists. If it's missing, create an unlocked
  # empty-password one via gnome-keyring-daemon --login. This avoids the
  # libsecret-hang trap that breaks `grdctl rdp set-credentials`.
  #
  # This service only runs once per session and only creates a keyring
  # if none exists. If your keyring is already populated, it leaves it
  # alone (and you'll need to manually unlock it some other way after
  # each reboot).
  systemd.user.services.grd-keyring-prep = {
    description = "Prepare empty-password keyring for GRD";
    wantedBy    = [ "default.target" ];
    before      = [ "gnome-remote-desktop.service" ];
    serviceConfig = {
      Type             = "oneshot";
      RemainAfterExit  = true;
      ExecStart = pkgs.writeShellScript "grd-keyring-prep" ''
        set -e
        KR="$HOME/.local/share/keyrings"
        if [ ! -e "$KR/login.keyring" ]; then
          mkdir -p "$KR"
          printf "\n" | ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon \
            --login --replace --components=secrets &
          sleep 2
        fi
      '';
    };
  };
}
