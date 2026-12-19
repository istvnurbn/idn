# Syncthing keeps ~/Sync the same on vermilion and hexley (NC-35): one
# folder, whole on every device, organised by subfolders. Syncthing folders
# can't nest, so a later folder with other devices or settings goes beside
# ~/Sync, not inside it. Sync isn't a backup: a deletion reaches every device.
# home-manager's module, so one config serves NixOS (a user service, running
# while steve is logged in) and macOS (a launchd agent).
{lib, ...}: let
  # Each device's ID: `syncthing device-id` on it, once Syncthing has started
  # there. Not a secret, it's a hash of the device's certificate. Syncthing
  # makes the certificate on its first start and keeps it in its state folder
  # (persisted below), so the ID only changes on a reinstall: update it here.
  # A device without an ID yet is left out.
  deviceIds = {
    vermilion = "J7YUIUL-DDCDCVS-IBILFT7-UD2E27U-E5SNJ6U-VVW2QFO-Q3VPEJY-PYEYNQY";
    hexley = "Q6VALOG-QEIW7ZO-KZPS56W-GJEOLPP-SUEPBAQ-QQ3637W-GTJW6L6-333RAQB";
  };
in {
  den.aspects.syncthing = {host, ...}: let
    peers = lib.filterAttrs (name: id: name != host.name && id != null) deviceIds;
  in {
    homeManager.services.syncthing = {
      enable = true;
      settings = {
        devices = lib.mapAttrs (_: id: {inherit id;}) peers;
        folders.sync = {
          path = "~/Sync";
          label = "Sync";
          devices = lib.attrNames peers;
          # macOS's Finder metadata, which Samba vetoes too. (?d) lets Syncthing
          # delete them when they're all that keeps a deleted folder alive.
          # These override any patterns set in the web UI.
          ignorePatterns = [
            "(?d).DS_Store"
            "(?d)._*"
          ];
        };
      };
    };

    # Without Sync, vermilion would boot with an empty folder, which Syncthing
    # can take for a deletion and send to every other device
    persistHome.directories = [
      "Sync"
      ".local/state/syncthing"
    ];
  };
}
