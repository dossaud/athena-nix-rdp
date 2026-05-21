## NOT a full file — these are the two changes you need to make in your
## existing /etc/nixos/configuration.nix to wire up the xrdp + MATE setup.
##
## (1) In the Athena `let`-block at the top of configuration.nix,
##     change the `desktop` value from "gnome" (or whatever you had)
##     to "mate":
##
##     let
##       version    = "unstable";
##       username   = "shanabuly";
##       hostname   = "quiet";
##       theme      = "frost";
##       desktop    = "mate";        # <-- change this line
##       dmanager   = "sddm";        # leave SDDM; it works fine with MATE
##       ...
##     in
##
## (2) Add ./xrdp.nix to your imports list. If you have an existing
##     `imports = [ ... ];` block, just add the line. Order doesn't matter.
##
##     imports = [
##       ./xrdp.nix              # <-- add this line
##       ./hardware-configuration.nix
##       # ... your other imports
##     ];
##
## After these two edits:
##   sudo nixos-rebuild switch
##   sudo reboot
##
## Then RDP from Windows to <your-ip>:3389 with your normal Linux
## username + password.
