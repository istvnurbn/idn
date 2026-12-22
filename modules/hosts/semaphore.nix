# semaphore: the Hetzner Cloud VPS (x86_64, UEFI) that has to keep working
# when home is down. It runs the tailnet's coordination server, the identity
# provider, the public website and the apps of its docker repo
# (semaphore-docker, checked out at /docker), all behind Traefik on 80/443.
#
# Its disk, swap size, exit node, Docker's forward deny, headscale's names and
# the peer it watches are settings in hosts.nix.
{den, ...}: {
  den.aspects.semaphore = {
    includes = with den.aspects; [
      qemu-guest
      # Disk id and swap size are settings in hosts.nix
      disko-btrfs-impermanence-main

      boot
      impermanence
      luks
      luks-ssh-unlock
      sops
      deploy-safety

      nix
      server-base
      server-internet-facing
      sudo
      openssh
      remote-shell
      shell
      tailscale

      docker
      service-users
      docker-stack
      alerts
      headscale
      atuin-server
    ];

    # Published to the fleet's SSH roster (see system/openssh.nix)
    ssh-keys.host = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKMLR0A0CZhXwfR2I5b/4ApMRkcjJg7QDVLjDjJ35GBn";

    nixos = {
      config,
      host,
      lib,
      ...
    }: let
      hostSecrets = import ../system/_host-secrets.nix host;
    in
      lib.mkMerge ([
          {
            # Hetzner hands out IPv4 by DHCP and the IPv6 /64 statically, via
            # fe80::1. Matched by type, since the interface's name isn't known
            # before the install; Kind=!* leaves Docker's veths and bridges alone.
            # The initrd (luks-ssh-unlock) only gets the IPv4 address.
            systemd.network.networks."10-uplink" = {
              matchConfig = {
                Type = "ether";
                Kind = "!*";
              };
              networkConfig.DHCP = "ipv4";
              address = ["2a01:4f8:1c1e:96aa::1/64"];
              routes = [{Gateway = "fe80::1";}];
            };

            # Traefik, on the host network (semaphore-docker)
            networking.firewall.allowedTCPPorts = [80 443];

            # A server keeps its own resolver, so a tailnet DNS problem can't
            # take its name resolution down with it
            services.tailscale.extraSetFlags = ["--accept-dns=false"];
          }
        ]
        # What the apps in semaphore-docker read, named by role (Traefik's and
        # Watchtower's are docker-stack's).
        ++ lib.optional hostSecrets.exists {
          sops.secrets = {
            svc-id-encryption-key.owner = "svc-id";
            svc-budget-oidc-secret.owner = "svc-budget";
            svc-app-admin-token = {};
          };
          # STS takes its token from the environment only; an env file is
          # read by the compose CLI (steve), not by the container
          sops.templates."sts.env" = {
            content = "ADMIN_TOKEN=${config.sops.placeholder.svc-app-admin-token}\n";
            owner = "steve";
          };
        });

    persist.directories = [
      # STS's own checkout, built in place (semaphore-docker/sts/README.md)
      {
        directory = "/srv/sts";
        user = "steve";
        group = "users";
        mode = "0755";
      }
      # azkomgecc's, the same way (semaphore-docker/azkomgecc/README.md)
      {
        directory = "/srv/azkomgecc";
        user = "steve";
        group = "users";
        mode = "0755";
      }
    ];
  };
}
