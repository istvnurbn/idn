# Samba on the data disk (server/nas-data.nix), for the LAN and the tailnet:
#
#   public    /mnt/data/public    everyone reads and writes, as the guest tango
#   media     /mnt/data/media     everyone reads, steve writes
#   torrents  /mnt/data/torrents  steve only
#   sync      /mnt/data/sync      steve only, as svc-sync (syncthing-nas)
#
# Guests need no account. steve's Samba password is not his login password;
# set it once with `sudo smbpasswd -a steve` (kept in /var/lib/samba).
# smbd and wsdd (Windows' network browsing) serve the LAN interface only, a
# host setting; Finder finds the server through avahi.
{
  den,
  lib,
  ...
}: let
  # What every share had on the old NAS: hidden dot files, symlinks
  # followed (within the share), new files group-writable and folders setgid
  common = {
    browseable = "yes";
    "hide dot files" = "yes";
    "hide special files" = "yes";
    "follow symlinks" = "yes";
    "create mask" = "0664";
    "force create mode" = "0664";
    "directory mask" = "2775";
    "force directory mode" = "2775";
    "veto files" = "/._*/.DS_Store/";
    "delete veto files" = "yes";
    "fruit:time machine" = "no";
  };
in {
  den.aspects.samba = {
    # The homelab group the shares belong to
    includes = [den.aspects.service-users];

    settings.interface = lib.mkOption {
      type = lib.types.str;
      example = "enp1s0";
      description = "LAN interface that smbd, wsdd and avahi serve";
    };

    nixos = {
      host,
      pkgs,
      ...
    }: let
      lan = host.settings.samba.interface;
      # nas-data's folders
      root = host.settings.disko-btrfs-data.mountpoint;
    in {
      services.samba = {
        enable = true;
        # Built with mDNS: smbd announces itself through avahi for Finder
        package = pkgs.samba4Full;

        settings =
          {
            global = {
              "server min protocol" = "SMB3_00";
              "use sendfile" = "yes";
              workgroup = "WORKGROUP";
              security = "user";
              logging = "systemd";
              # Anyone without an account here is the guest
              "map to guest" = "bad user";
              "guest account" = "tango";

              # The LAN address only, not Docker's bridges. Tailnet devices
              # reach it too, through the route parallax advertises to
              # 10.0.10.10/32: the packets come in on tailscale0 (trusted), and
              # Linux delivers them to a socket bound to that address whatever
              # interface they arrive on. Away from home, the Files app uses
              # smb://10.0.10.10 as it does on the LAN.
              interfaces = "lo ${lan}";
              "bind interfaces only" = "yes";

              "load printers" = "no";
              printing = "bsd";
              "printcap name" = "/dev/null";
              "disable spoolss" = "yes";
              "show add printer wizard" = "no";

              "vfs objects" = "catia fruit streams_xattr";
              "fruit:nfs_aces" = "no";
              "fruit:zero_file_id" = "yes";
              "fruit:metadata" = "stream";
              "fruit:encoding" = "native";
              "fruit:copyfile" = "yes";
              "fruit:model" = "MacSamba";
            };

            public =
              common
              // {
                path = "${root}/public";
                comment = "Public files";
                "guest ok" = "yes";
                "guest only" = "yes";
                "read only" = "no";
                "force user" = "tango";
                "force group" = "homelab";
              };

            media =
              common
              // {
                path = "${root}/media";
                comment = "Media files";
                "guest ok" = "yes";
                "read only" = "yes";
                "write list" = "steve";
              };

            torrents =
              common
              // {
                path = "${root}/torrents";
                comment = "Downloads";
                "valid users" = "steve";
                "read only" = "no";
              };
          }
          # Syncthing's folder (services/syncthing.nix). steve's files are
          # written as svc-sync, Syncthing's user, and private to it like the
          # folder: no group access.
          // lib.optionalAttrs (host.hasAspect den.aspects.syncthing-nas) {
            sync =
              common
              // {
                path = "${root}/sync";
                comment = "Synced files";
                "valid users" = "steve";
                "read only" = "no";
                "force user" = "svc-sync";
                "force group" = "svc-sync";
                "create mask" = "0600";
                "force create mode" = "0600";
                "directory mask" = "0700";
                "force directory mode" = "0700";
              };
          };
      };

      services.samba-wsdd = {
        enable = true;
        interface = lan;
      };

      services.avahi.settings.server.allow-interfaces = [lan];

      networking.firewall.interfaces.${lan} = {
        # SMB, and wsdd's metadata over HTTP
        allowedTCPPorts = [445 5357];
        # wsdd's discovery
        allowedUDPPorts = [3702];
      };

      # The guest account, files written as it are group homelab's
      # "Calling yourself Tango in the land of samba"
      # - Non ci sono due senza quattro (1984)
      users.users.tango = {
        isSystemUser = true;
        uid = 500;
        group = "homelab";
      };
    };

    # passdb (steve's Samba password) and the server's own secrets
    persist.directories = ["/var/lib/samba"];
  };
}
