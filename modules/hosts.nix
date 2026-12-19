{inputs, ...}: {
  den.hosts.aarch64-darwin.hexley = {
    # nixpkgs-unstable through the darwin input (flake-inputs.nix), Home
    # Manager to match.
    home-manager.module = inputs.home-manager-unstable.darwinModules.home-manager;
    users.steve = {};
  };

  den.hosts.x86_64-linux.vermilion = {
    # Built from nixpkgs-unstable (Nyx's pin), Home Manager to match. So is
    # hexley; every other host stays on stable. stateVersion is unaffected
    # (dendritic.nix).
    instantiate = inputs.nixpkgs-unstable.lib.nixosSystem;
    home-manager.module = inputs.home-manager-unstable.nixosModules.home-manager;
    users.steve = {};
    settings = {
      disko-btrfs-impermanence-main = {
        device = "/dev/disk/by-id/nvme-CT1000T710SSD8_2536530B906D";
        swapSize = "48G";
        resumeOffset = 533760;
      };
      disko-btrfs-data.device = "/dev/disk/by-id/nvme-CT2000T710SSD8_2532525EB150";
      moonshine = {
        gpu = "0000:03:00.0";
        interfaces = ["eno1"];
      };
    };
  };

  # Hetzner Cloud VPS: tailnet coordination, identity, website (hosts/semaphore.nix)
  den.hosts.x86_64-linux.semaphore = {
    users.steve = {};
    settings = {
      disko-btrfs-impermanence-main = {
        device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_113613760";
        swapSize = "4G";
      };
      tailscale.exitNode = true;
      # docker-stack's four, then the apps of semaphore-docker
      service-users.roles = ["svc-proxy" "svc-update" "svc-socket-ro" "svc-socket-update" "svc-budget" "svc-id" "svc-web" "svc-app"];
      docker = {
        denyForwarded = true;
        admins = ["steve"];
      };
      headscale = {
        domain = "headscale.ittaspajtatanc.hu";
        baseDomain = "tail.ittaspajtatanc.hu";
        issuer = "https://id.ittaspajtatanc.hu";
        headscaleClientId = "53fcf50f-f7fb-4911-a600-cde6a0d33d37";
        headplaneClientId = "c42e12bb-855b-4a31-8ad1-4d35ae59bd82";
      };
      alerts = {
        peer = "parallax";
        # Every public name; they're in Certificate Transparency logs anyway
        certHosts =
          map (n: "${n}ittaspajtatanc.hu") ["" "www." "id." "budget." "sts." "atuin." "headscale." "reverse-proxy."]
          ++ ["azkomgecc.com" "www.azkomgecc.com"];
      };
    };
  };

  # Home mini PC: NAS, media apps, the TV's Moonlight kiosk (hosts/parallax.nix)
  den.hosts.x86_64-linux.parallax = let
    lan = "enp89s0";
  in {
    users.steve = {};
    settings = {
      parallax = {
        inherit lan;
        spare = "enp88s0";
      };
      disko-btrfs-impermanence-main = {
        device = "/dev/disk/by-id/nvme-KINGSTON_OM8PGP4512Q-A0_50026B73828A0217";
        swapSize = "8G";
      };
      disko-btrfs-data.device = "/dev/disk/by-id/ata-Samsung_SSD_870_EVO_4TB_S758NX0Y105147W";
      tailscale.exitNode = true;
      # docker-stack's four, then the apps of parallax-docker
      service-users.roles = [
        "svc-proxy"
        "svc-update"
        "svc-socket-ro"
        "svc-socket-update"
        "svc-dash"
        "svc-files"
        "svc-index"
        "svc-movies"
        "svc-series"
        "svc-subs"
        "svc-download"
        "svc-download-db"
        "svc-download-ui"
        "svc-media"
        "svc-grab"
        "svc-music"
        "svc-audio"
        "svc-sync"
      ];
      docker.admins = ["steve"];
      samba.interface = lan;
      alerts = {
        peer = "semaphore";
        peerUrl = "https://ittaspajtatanc.hu";
        # One wildcard certificate covers every app
        certHosts = ["kresz.ittaspajtatanc.hu"];
        smart = true;
      };
    };
  };

  den.hosts.x86_64-linux.loophole = {
    wsl.enable = true;
    users.steve = {};
  };
}
