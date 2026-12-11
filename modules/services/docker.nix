{lib, ...}: {
  flake-file.inputs.dtop = {
    url = "github:amir20/dtop";
    inputs.nixpkgs.follows = "nixpkgs-unstable";
    inputs.flake-utils.follows = "flake-utils";
  };

  den.aspects.docker = {
    # Docker publishes ports with its own NAT rules, past the NixOS firewall.
    # On a host reachable from the internet, this drops every new connection
    # Docker would forward into a container unless it comes from a Docker
    # bridge or the tailnet, so a port published by mistake stays closed.
    # Reverse proxies run on the host network and are unaffected.
    settings = {
      denyForwarded = lib.mkEnableOption "dropping forwarded connections into containers from anywhere but Docker bridges and the tailnet";

      # The docker group is root-equivalent: a member can start a privileged
      # container with / mounted. So it goes only to the users named here,
      # never to every user of the host.
      admins = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Users in the docker group, which is root-equivalent";
      };
    };

    nixos = {
      host,
      inputs',
      lib,
      ...
    }: {
      virtualisation.docker = {
        enable = true;
        storageDriver = "btrfs";
        autoPrune = {
          enable = true;
          dates = "weekly";
        };
        # A port published without an address (`8080:80`) lands on
        # loopback instead of every interface
        daemon.settings.ip = "127.0.0.1";
      };

      # DOCKER-USER is the chain Docker leaves to us: it runs first for every
      # forwarded packet, and Docker never flushes it. Replies, container
      # traffic and the tailnet (exit-node traffic included) go on to
      # Docker's own rules; anything else is dropped.
      networking.firewall = lib.mkIf host.settings.docker.denyForwarded {
        extraCommands = ''
          ip46tables -w -N DOCKER-USER 2>/dev/null || true
          ip46tables -w -F DOCKER-USER
          ip46tables -w -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
          ip46tables -w -A DOCKER-USER -i docker0 -j RETURN
          ip46tables -w -A DOCKER-USER -i br-+ -j RETURN
          ip46tables -w -A DOCKER-USER -i tailscale0 -j RETURN
          ip46tables -w -A DOCKER-USER -j DROP
        '';
        extraStopCommands = ''
          ip46tables -w -F DOCKER-USER 2>/dev/null || true
        '';
      };

      environment.systemPackages = [inputs'.dtop.packages.default];

      users.users = lib.genAttrs host.settings.docker.admins (_: {extraGroups = ["docker"];});
    };

    darwin = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        colima
        docker
      ];
    };

    persist = {
      directories = [
        "/var/lib/docker"
        # The host's private repo of compose files, checked out by its user.
        # Containers keep their state in /persist/appdata, not here.
        "/docker"
      ];
    };
  };
}
