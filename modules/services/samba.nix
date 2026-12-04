# Samba on the data disk (server/nas-data.nix), for the LAN only:
#
#   public    /mnt/data/public    everyone reads and writes, as the guest tango
#   media     /mnt/data/media     everyone reads, steve writes
#   torrents  /mnt/data/torrents  steve only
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
  root = "/mnt/data"; # nas-data's folders

  # What every share had on the old NAS: hidden dot files, symlinks
  # followed, new files group-writable and folders setgid
  common = {
    browseable = "yes";
    "hide dot files" = "yes";
    "hide special files" = "yes";
    "follow symlinks" = "yes";
    "wide links" = "yes";
    "create mask" = "0664";
    "force create mode" = "0664";
    "directory mask" = "2775";
    "force directory mode" = "2775";
    # Extra options for Apple devices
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
    in {
      services.samba = {
        enable = true;
        # Built with mDNS: smbd announces itself through avahi for Finder
        package = pkgs.samba4Full;

        settings = {
          global = {
            "server min protocol" = "SMB3_00";
            "use sendfile" = "yes";
            workgroup = "WORKGROUP";
            security = "user";
            logging = "systemd";
            # Anyone without an account here is the guest
            "map to guest" = "bad user";
            "guest account" = "tango";
            # Global only (ignored inside a share); wide links need it off
            "unix extensions" = "no";

            # The LAN only: not the tailnet, not Docker's bridges
            interfaces = "lo ${lan}";
            "bind interfaces only" = "yes";

            # Disable printer sharing
            "load printers" = "no";
            printing = "bsd";
            "printcap name" = "/dev/null";
            "disable spoolss" = "yes";
            "show add printer wizard" = "no";

            # Extra options for Apple devices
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
        };
      };

      services.samba-wsdd = {
        enable = true;
        interface = lan;
      };

      services.avahi.allowInterfaces = [lan];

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
