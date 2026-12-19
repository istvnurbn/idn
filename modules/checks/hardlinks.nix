# Hardlink check for the data disk (server/nas-data.nix). disko lays out the
# real data disk, the host is installed onto it and booted, and then, as
# the services' own users and through one bind mount the way a container
# sees the disk, a "download" in torrents/ is hardlinked into media/. It
# fails when that stops working: the two paths end up on different devices
# (someone split them into subvolumes), the link count isn't 2, or the
# folders lose the group write that fs.protected_hardlinks requires.
#
#   nix build .#checks.x86_64-linux.install-hardlinks -L
{
  den,
  inputs,
  lib,
  ...
}: let
  installTest = import ./_install-test.nix {inherit inputs lib;};
in {
  den.hosts.x86_64-linux.install-hardlinks = lib.mkMerge [
    (installTest {
      # A real user, so nas-data's provides.to-users is part of the test
      users.steve = {};
      extraChecks = ''
        machine.wait_for_unit("nas-data-layout.service")

        def as_service(user, command):
            # The disk as one bind mount at /data, like a container sees it.
            # UMask 022 is a strict app: the folders' default ACL must still
            # leave the file group-writable.
            return f"systemd-run --wait --pipe --quiet -p User={user} -p UMask=0022 -p BindPaths=/mnt/data:/data -- {command}"

        with subtest("the kernel protects hardlinks, so whose file it is matters"):
            assert machine.succeed("sysctl -n fs.protected_hardlinks").strip() == "1"

        with subtest("a download in torrents/ hardlinks into media/ as another service's user"):
            machine.succeed(as_service("svc-download", "/bin/sh -c 'echo episode > /data/torrents/probe.mkv'"))
            machine.succeed(as_service("svc-series", "/run/current-system/sw/bin/ln /data/torrents/probe.mkv /data/media/tvshows/probe.mkv"))
            (dev_t, links_t, owner, group), (dev_m, links_m, _, _) = [
                line.split()
                for line in machine.succeed(
                    "stat -c '%d %h %U %G' /mnt/data/torrents/probe.mkv /mnt/data/media/tvshows/probe.mkv"
                ).splitlines()
            ]
            assert dev_t == dev_m, f"torrents/ is on device {dev_t}, media/ on {dev_m}: split into subvolumes?"
            assert links_t == links_m == "2", f"link count is {links_t}, not 2"
            assert (owner, group) == ("svc-download", "homelab"), (owner, group)

        with subtest("without group write the link is refused, so the check above means something"):
            machine.succeed(as_service("svc-download", "/bin/sh -c 'echo x > /data/torrents/private.mkv'"))
            machine.succeed("chmod g-w /mnt/data/torrents/private.mkv")
            machine.fail(as_service("svc-series", "/run/current-system/sw/bin/ln /data/torrents/private.mkv /data/media/tvshows/private.mkv"))
      '';
    })
    {
      # disko's test swaps in its own disks, so the paths are placeholders
      settings = {
        disko-btrfs-impermanence-main = {
          device = "/dev/vda";
          swapSize = "256M";
        };
        disko-btrfs-data.device = "/dev/vdb";
        # The two users the checks above act as
        service-users.roles = ["svc-download" "svc-series"];
      };
    }
  ];

  den.aspects.install-hardlinks.includes = with den.aspects; [boot disko-btrfs-impermanence-main nas-data];
}
