# parallax: the home mini PC (Intel, x86_64 UEFI). The LAN's NAS (Samba on
# the data disk), the apps of its docker repo (parallax-docker, checked out
# at /docker) behind Traefik at *.kresz.ittaspajtatanc.hu for the LAN and
# the tailnet, and the TV's Moonlight kiosk. The router forwards only the
# media server's port and the torrent client's peer port to it.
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
      firmware
      # Disk ids and swap size are settings in hosts.nix
      disko-btrfs-impermanence-main
      disko-btrfs-data

      boot
      secure-boot
      impermanence
      luks
      luks-ssh-unlock
      sops
      deploy-safety

      nix
      server-base
      sudo
      openssh
      shell
      avahi
      tailscale

      docker
      service-users
      docker-stack
      nas-data
      samba
      alerts
      moonlight-kiosk
    ];

    # Published to the fleet's SSH roster (see system/openssh.nix)
    ssh-keys.host = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPTy7myqqGJBXUfv048DsovwXIjUog60LR4GQWuLDFsy";

    nixos = {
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
              # What nixos-generate-config found at the install (2026-12-12),
              # plus usb_storage and igc.
              initrd.availableKernelModules = [
                "xhci_pci"
                "thunderbolt"
                "ahci"
                "nvme"
                "usbhid"
                "usb_storage"
                "uas"
                "sd_mod"
                "rtsx_pci_sdmmc"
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

            # The media server and the torrent client publish on 10.0.10.10,
            # which Docker can't bind before the LAN is up
            systemd.services.docker = {
              wants = ["network-online.target"];
              after = ["network-online.target"];
            };

            # Traefik, on the host network (parallax-docker), for the LAN, the
            # tailnet (trusted by the tailscale aspect) and containers that
            # reach each other's *.kresz names
            networking.firewall.interfaces = {
              ${cfg.lan}.allowedTCPPorts = [80 443];
              "br-+".allowedTCPPorts = [443];
            };

            services.tailscale.extraSetFlags = [
              # A server keeps its own resolver, so a tailnet DNS problem
              # can't take its name resolution down with it
              "--accept-dns=false"
              # *.kresz resolves to 10.0.10.10 (NextDNS), and tailnet clients
              # get there through parallax
              "--advertise-routes=10.0.10.10/32"
            ];
          }

          # The multi-room audio server of parallax-docker, on the host network:
          # it finds the speakers over mDNS, and they connect back to it
          {
            # Its role user, here rather than in service-users, which gives every
            # server every role. TODO(NC-38)
            users.groups.svc-audio.gid = 519;
            users.users.svc-audio = {
              isSystemUser = true;
              uid = 519;
              group = "svc-audio";
              # Reads media/music on the data disk
              extraGroups = ["homelab"];
            };

            # Its ports, on the LAN only (tailscale0 is trusted already). Each
            # one's source is cited in its parallax-docker stack.
            networking.firewall.interfaces.${cfg.lan} = {
              allowedTCPPorts = [
                8095 # web UI and API, also behind Traefik
                8097 # stream server: the speakers pull the audio from it
                8927 # Sendspin
                39831 # AirPlay remote control (DACP): the first free port from 39831
              ];
              allowedUDPPorts = [
                5353 # mDNS (avahi opens it too)
                # AirPlay 2's PTP timing. It runs as svc-audio, which may bind
                # them since docker-stack makes ports from 80 up unprivileged.
                319
                320
              ];
              # AirPlay's NTP timing and RTP control sockets take whatever port
              # the kernel hands out (ip_local_port_range, 32768-60999), and the
              # speakers start those flows
              allowedUDPPortRanges = [
                {
                  from = 32768;
                  to = 60999;
                }
              ];
            };
          }
        ]
        # What the apps in parallax-docker read, named by role (Traefik's and
        # Watchtower's are docker-stack's).
        ++ lib.optional hostSecrets.exists {
          sops.secrets =
            {
              svc-download-db-password.owner = "svc-download-db";
              # The same password for the torrent UI, as its own user's file
              svc-download-ui-db-password = {
                key = "svc-download-db-password";
                owner = "svc-download-ui";
              };
            }
            # The dashboard's widget keys, one file each, named by role
            // lib.genAttrs (map (role: "svc-dash-keys/${role}") ["series" "movies" "index" "subs" "media"]) (_: {owner = "svc-dash";});
        });
  };
}
