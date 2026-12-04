# parallax: the home mini PC (Intel, x86_64 UEFI). The LAN's NAS (Samba on
# the data disk), the apps of its docker repo (parallax-docker, checked out
# at /docker) behind Traefik at *.kresz.ittaspajtatanc.hu for the LAN and
# the tailnet, and the TV's Moonlight kiosk. The router forwards only Plex
# and the torrent client's peer port to it.
#
# Its disks, NICs, exit node, Samba interface and alerts are settings in
# hosts.nix.
{
  den,
  lib,
  ...
}: {
  den.aspects.parallax = {
    settings = {
      lan = lib.mkOption {
        type = lib.types.str;
        example = "enp1s0";
        description = "The LAN NIC, on 10.0.10.10/24";
      };
      spare = lib.mkOption {
        type = lib.types.str;
        example = "enp2s0";
        description = "The second NIC, left unconfigured (kept for Home Assistant)";
      };
    };

    # Not server-internet-facing: it locks kernel module loading after boot,
    # and the kiosk loads Bluetooth and USB controller modules on hotplug
    includes = with den.aspects; [
      # Hardware
      firmware
      # Disk ids and swap size are settings in hosts.nix
      disko-btrfs-impermanence-main
      disko-btrfs-data

      # System
      boot
      secure-boot
      impermanence
      luks
      luks-ssh-unlock
      sops
      deploy-safety

      # Base
      nix
      server-base
      sudo
      openssh
      shell
      avahi
      tailscale

      # Services
      docker
      service-users
      nas-data
      samba
      alerts
      moonlight-kiosk
    ];

    # ssh-keys.host: parallax's host key, published to the fleet once it's
    # installed (MIGRATION.md)

    nixos = {
      config,
      host,
      lib,
      ...
    }: let
      cfg = host.settings.parallax;
      hostSecrets = import ../system/_host-secrets.nix host;
    in
      lib.mkMerge ([
          {
            boot = {
              initrd.availableKernelModules = [
                "xhci_pci"
                "ahci"
                "nvme"
                "usbhid"
                "usb_storage"
                "sd_mod"
                # Wired NIC, for the initrd's SSH fallback (luks-ssh-unlock)
                "igc"
              ];
              kernelModules = ["kvm-intel"];
            };
            hardware.cpu.intel.updateMicrocode = true;

            # A fixed address: Docker publishes on it and NextDNS points
            # *.kresz at it. The router keeps its reservation, which the
            # initrd's DHCP gets for SSH unlocking.
            networking.useDHCP = false;
            systemd.network.networks = {
              "10-lan" = {
                matchConfig.Name = cfg.lan;
                address = ["10.0.10.10/24"];
                gateway = ["10.0.10.1"];
                dns = ["10.0.10.1"];
              };
              "20-spare" = {
                matchConfig.Name = cfg.spare;
                linkConfig.Unmanaged = true;
              };
            };

            # Plex and the torrent client publish on 10.0.10.10, which Docker
            # can't bind before the LAN is up
            systemd.services.docker = {
              wants = ["network-online.target"];
              after = ["network-online.target"];
            };

            # Traefik, on the host network (parallax-docker), for the LAN, the
            # tailnet (trusted by the tailscale aspect) and containers that
            # reach each other's *.kresz names. It runs as svc-proxy, and Docker
            # gives a non-root container there no capabilities, so ports from
            # 80 up are unprivileged here. Below 80, sshd's 22 among them, they
            # stay privileged.
            networking.firewall.interfaces = {
              ${cfg.lan}.allowedTCPPorts = [80 443];
              "br-+".allowedTCPPorts = [443];
            };
            boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 80;

            services.tailscale.extraSetFlags = [
              # A server keeps its own resolver, so a tailnet DNS problem
              # can't take its name resolution down with it
              "--accept-dns=false"
              # *.kresz resolves to 10.0.10.10 (NextDNS), and tailnet clients
              # get there through parallax
              "--advertise-routes=10.0.10.10/32"
            ];
          }
        ]
        # What the containers in parallax-docker read, named by role. Until
        # the host's secrets file exists there is nothing to declare.
        ++ lib.optional hostSecrets.exists {
          sops.secrets =
            {
              # Traefik: DNS-01 token (zone-scoped) and the dashboard's htpasswd
              cloudflare-dns-token = {
                sopsFile = hostSecrets.file;
                owner = "svc-proxy";
              };
              traefik-dashboard-users = {
                sopsFile = hostSecrets.file;
                owner = "svc-proxy";
              };
              svc-download-db-password = {
                sopsFile = hostSecrets.file;
                owner = "svc-download-db";
              };
            }
            # The dashboard's widget keys, one file each
            // lib.genAttrs (map (app: "svc-dash-keys/${app}") ["sonarr" "radarr" "prowlarr" "bazarr" "plex"]) (_: {
              sopsFile = hostSecrets.file;
              owner = "svc-dash";
            });
          sops.templates = {
            # The updater's Pushover URL, read from the file by the container
            watchtower-url = {
              content = "pushover://shoutrrr:${config.sops.placeholder.pushover-token}@${config.sops.placeholder.pushover-user}/";
              owner = "svc-update";
            };
            # The torrent UI takes its database password from the environment
            # only; an env file is read by the compose CLI (steve), not by
            # the container
            "qui.env" = {
              content = "QUI__DATABASE_PASSWORD=${config.sops.placeholder.svc-download-db-password}\n";
              owner = "steve";
            };
          };
        });
  };
}
