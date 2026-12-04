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
      # Hardware
      qemu-guest
      # Disk id and swap size are settings in hosts.nix
      disko-btrfs-impermanence-main

      # System
      boot
      impermanence
      luks
      luks-ssh-unlock
      sops
      deploy-safety

      # Base
      nix
      server-base
      server-internet-facing
      sudo
      openssh
      shell
      tailscale

      # Services
      docker
      service-users
      alerts
      headscale
      atuin-server
    ];

    # ssh-keys.host: semaphore's host key, published to the fleet once it's
    # installed (MIGRATION.md)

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

            # Traefik, on the host network (semaphore-docker). It runs as
            # svc-proxy, and Docker gives a non-root container there no
            # capabilities, so ports from 80 up are unprivileged here. Below
            # 80, sshd's 22 among them, they stay privileged.
            networking.firewall.allowedTCPPorts = [80 443];
            boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 80;

            # A server keeps its own resolver, so a tailnet DNS problem can't
            # take its name resolution down with it
            services.tailscale.extraSetFlags = ["--accept-dns=false"];
          }
        ]
        # What the containers in semaphore-docker read, named by role. Until
        # the host's secrets file exists there is nothing to declare.
        ++ lib.optional hostSecrets.exists {
          sops.secrets = {
            # Traefik: DNS-01 token (zone-scoped) and the dashboard's htpasswd
            cloudflare-dns-token = {
              sopsFile = hostSecrets.file;
              owner = "svc-proxy";
            };
            traefik-dashboard-users = {
              sopsFile = hostSecrets.file;
              owner = "svc-proxy";
            };
            svc-id-encryption-key = {
              sopsFile = hostSecrets.file;
              owner = "svc-id";
            };
            svc-budget-oidc-secret = {
              sopsFile = hostSecrets.file;
              owner = "svc-budget";
            };
            svc-app-admin-token.sopsFile = hostSecrets.file;
          };
          sops.templates = {
            # The updater's Pushover URL, read from the file by the container
            watchtower-url = {
              content = "pushover://shoutrrr:${config.sops.placeholder.pushover-token}@${config.sops.placeholder.pushover-user}/";
              owner = "svc-update";
            };
            # STS takes its token from the environment only; an env file is
            # read by the compose CLI (steve), not by the container
            "sts.env" = {
              content = "ADMIN_TOKEN=${config.sops.placeholder.svc-app-admin-token}\n";
              owner = "steve";
            };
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
    ];
  };
}
