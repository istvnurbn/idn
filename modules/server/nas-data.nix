# The data disk's folders, laid out for hardlinks (TRaSH Guides):
#
#   /mnt/data/torrents/     the torrent client downloads here
#   /mnt/data/media/        movies/, tvshows/, music/, metube/
#   /mnt/data/public/       everyone on the LAN (services/samba.nix)
#
# HARD RULE: these are plain folders on ONE btrfs filesystem, in its one
# top-level subvolume (disko-btrfs-data). Never split them into subvolumes,
# datasets or disks, and never rename them: a hardlink can't cross a
# subvolume, so finished downloads would be copied instead of linked and
# the whole *arr setup breaks. checks/hardlinks.nix fails if that happens.
#
# Containers mount the disk as one bind mount at the same path, /data (or
# /data/torrents for the torrent client): link(2) fails across two mounts
# even on the same filesystem.
{den, ...}: let
  # TODO(NC-28): read disko-btrfs-data's mountpoint instead of copying it (also
  # services/samba.nix and checks/samba.nix).
  root = "/mnt/data"; # disko-btrfs-data's mountpoint
in {
  den.aspects.nas-data = {
    includes = with den.aspects; [
      disko-btrfs-data
      # The homelab group and the users that write here
      service-users
    ];

    nixos = {
      config,
      lib,
      pkgs,
      ...
    }: let
      # setgid homelab, plus a default ACL so that whatever any service
      # creates stays group-writable whatever its umask. The kernel's
      # fs.protected_hardlinks (on by default) only lets one user hardlink
      # another user's file if it can write that file.
      rules = pkgs.writeText "nas-data.conf" (lib.concatMapStrings (dir: ''
          d ${root}/${dir} 2775 root homelab - -
          a+ ${root}/${dir} - - - - default:group:homelab:rwx
        '') [
          ""
          "torrents"
          "media"
          "media/movies"
          "media/tvshows"
          "media/music"
          "media/metube"
          "public"
        ]);
    in {
      # Only once the disk is mounted: before that (or if its key is
      # missing) the folders would land on the root filesystem underneath.
      systemd.services.nas-data-layout = {
        description = "Create the data disk's folders";
        wantedBy = ["multi-user.target"];
        unitConfig.RequiresMountsFor = root;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${config.systemd.package}/bin/systemd-tmpfiles --create ${rules}";
        };
      };

      # Same reason: without the disk, containers would write downloads and
      # media to the root filesystem instead
      systemd.services.docker = lib.mkIf config.virtualisation.docker.enable {
        unitConfig.RequiresMountsFor = root;
      };
    };

    # Locally, the host's user reads and writes media/ and torrents/ too
    provides.to-users = {user, ...}: {
      nixos.users.users.${user.name}.extraGroups = ["homelab"];
    };
  };
}
