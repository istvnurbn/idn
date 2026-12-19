# One fixed system user per container service on the servers. Each runs as
# its own user with its own group (GID = UID), so a service's files and
# processes are its alone and keep their owner across reinstalls.
#
# The UIDs live here, once; each host lists the roles its containers run as
# (settings.service-users.roles in hosts.nix) and gets only those users.
#
# The names say what a service does, not what it is: iDN is public, so
# which app runs as which user lives in each host's private docker repo.
# The numbers are parallax's old ones where the role existed, so its
# restored appdata keeps its owners. 512 and 514 are retired; don't reuse
# them.
{lib, ...}: let
  roles = {
    svc-proxy = 501; # reverse proxy
    svc-dash = 502;
    svc-files = 503; # file browser
    svc-index = 504; # indexer manager
    svc-movies = 505; # film manager
    svc-series = 506; # series manager
    svc-subs = 507; # subtitles
    svc-download = 508; # torrent client
    svc-download-db = 509; # torrent UI's database
    svc-download-ui = 510; # torrent UI
    svc-media = 511; # media server
    svc-grab = 513; # video downloader
    svc-music = 515; # music server
    svc-update = 516; # container updater
    svc-socket-ro = 517; # read-only Docker socket proxy
    svc-socket-update = 518; # the updater's Docker socket proxy
    svc-audio = 519; # music player
    svc-budget = 520;
    svc-id = 521; # identity provider
    svc-web = 522; # static website
    svc-app = 523; # self-built app
    svc-sync = 524; # file sync
  };

  # These read or write the data disk (nas-data.nix). Files there belong to
  # homelab and stay group-writable, which hardlinking between users needs.
  dataRoles = [
    "svc-files"
    "svc-movies"
    "svc-series"
    "svc-subs"
    "svc-download"
    "svc-download-ui"
    "svc-media"
    "svc-grab"
    "svc-music"
    "svc-audio"
  ];
in {
  den.aspects.service-users = {
    settings.roles = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (lib.attrNames roles));
      default = [];
      example = ["svc-proxy" "svc-update"];
      description = "The role users this host's containers run as";
    };

    nixos = {host, ...}: let
      mine = lib.getAttrs host.settings.service-users.roles roles;
    in {
      users.groups =
        lib.mapAttrs (_: gid: {inherit gid;}) mine
        // {
          # The data disk's shared group, the same GID as before
          homelab.gid = 1337;
        };

      users.users =
        lib.mapAttrs (name: uid: {
          isSystemUser = true;
          inherit uid;
          group = name;
          extraGroups = lib.optional (lib.elem name dataRoles) "homelab";
        })
        mine;
    };
  };
}
