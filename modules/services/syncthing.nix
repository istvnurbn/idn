# Syncthing keeps ~/Sync the same on vermilion and hexley, and parallax
# keeps the always-on copy with old versions (NC-35): one folder, whole on
# every device, organised by subfolders. Syncthing folders can't nest, so a
# later folder with other devices or settings goes beside ~/Sync, not inside
# it. Sync isn't a backup: a deletion reaches every device, and only
# parallax's versions keep what was deleted or overwritten.
#
#   syncthing      the desktops: home-manager's module, so one config serves
#                  NixOS (a user service, while steve is logged in) and macOS
#                  (a launchd agent)
#   syncthing-nas  parallax: a system service as svc-sync, the folder on the
#                  data disk, shared over Samba (services/samba.nix)
{
  den,
  lib,
  ...
}: let
  # Each device's ID: `syncthing device-id` on it, once Syncthing has started
  # there (on parallax: `sudo -u svc-sync syncthing device-id --home
  # /var/lib/syncthing/.config/syncthing`). Not a secret, it's a hash of the
  # device's certificate. Syncthing makes the certificate on its first start
  # and keeps it in its state folder (persisted), so the ID only changes on a
  # reinstall: update it here. A device without an ID yet is left out.
  deviceIds = {
    vermilion = "J7YUIUL-DDCDCVS-IBILFT7-UD2E27U-E5SNJ6U-VVW2QFO-Q3VPEJY-PYEYNQY";
    hexley = "Q6VALOG-QEIW7ZO-KZPS56W-GJEOLPP-SUEPBAQ-QQ3637W-GTJW6L6-333RAQB";
    parallax = "C2UGDE2-PXOPCYI-7RWVR5J-CMLEOAC-INAL3E2-H5KKZAP-NOMQEA3-FU7V2QU";
  };

  # Every other device with an ID, and the folder shared with them
  peers = host: lib.filterAttrs (name: id: name != host.name && id != null) deviceIds;
  settings = host: path: {
    devices = lib.mapAttrs (_: id: {inherit id;}) (peers host);
    folders.sync = {
      inherit path;
      label = "Sync";
      devices = lib.attrNames (peers host);
      # macOS's Finder metadata, which Samba vetoes too. (?d) lets Syncthing
      # delete them when they're all that keeps a deleted folder alive.
      # These override any patterns set in the web UI.
      ignorePatterns = [
        "(?d).DS_Store"
        "(?d)._*"
      ];
    };
  };
in {
  den.aspects.syncthing = {host, ...}: {
    homeManager.services.syncthing = {
      enable = true;
      settings = settings host "~/Sync";
    };

    # Without Sync, vermilion would boot with an empty folder, which Syncthing
    # can take for a deletion and send to every other device
    persistHome.directories = [
      "Sync"
      ".local/state/syncthing"
    ];
  };

  den.aspects.syncthing-nas = {
    includes = with den.aspects; [
      # The data disk, svc-sync, and the LAN interface Samba serves
      nas-data
      service-users
      samba
    ];

    nixos = {
      host,
      pkgs,
      ...
    }: let
      root = host.settings.disko-btrfs-data.mountpoint;
      path = "${root}/sync";
    in {
      services.syncthing = {
        enable = true;
        user = "svc-sync";
        group = "svc-sync";
        # The default dataDir, /var/lib/syncthing, holds only the keys and
        # the database (persisted below); the files live on the data disk.
        # The web UI stays on 127.0.0.1:8384: reach it through an SSH tunnel.
        settings = lib.recursiveUpdate (settings host path) {
          # Keeps every version for a day, then fewer as they age, for a year
          folders.sync.versioning.type = "staggered";
        };
      };

      systemd.services.syncthing = {
        # Without the disk, the folder would be an empty one on the root
        # filesystem
        unitConfig.RequiresMountsFor = root;
        # The folder is svc-sync's alone. The data disk's root is
        # root:homelab with a default ACL giving homelab rwx, which a new
        # folder there inherits: drop it, so no media container can read it.
        serviceConfig.ExecStartPre = "+${pkgs.writeShellScript "syncthing-folder" ''
          ${pkgs.coreutils}/bin/install -d -m 0700 -o svc-sync -g svc-sync ${path}
          ${pkgs.acl}/bin/setfacl -b -k ${path}
        ''}";
      };

      # Transfers and local discovery, on the LAN (tailscale0 is trusted)
      networking.firewall.interfaces.${host.settings.samba.interface} = {
        allowedTCPPorts = [22000];
        allowedUDPPorts = [21027 22000];
      };
    };

    persist.directories = [
      {
        directory = "/var/lib/syncthing";
        user = "svc-sync";
        group = "svc-sync";
        mode = "0700";
      }
    ];
  };
}
