{den, ...}: {
  den.aspects.vermilion = {
    includes = with den.aspects; [
      firmware
      amdcpu
      amdgpu
      audio
      bluetooth
      coolercontrol
      openlogi
      openrgb
      lact
      # Disk ids, swap size and resume offset are settings in hosts.nix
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
      chaotic
      networking
      avahi
      locale
      sudo
      openssh
      remote-shell
      shell
      tailscale
      syncthing

      devel
      media-cli

      plymouth
      plasma
      fonts
      desktop-base
      firefox
      helium
      tor
      office
      flatpak
      media
      claude

      gaming-base
      steam
      faugus
      moonshine

      # nixos-rebuild build-vm / .#…vermilion.config.system.build.vm logs in
      # as steve on tty1; only the VM gets it (virtualisation.vmVariant)
      (den.batteries.vm-autologin "steve")
    ];

    # Published to the fleet's SSH roster (see system/openssh.nix)
    ssh-keys = {
      host = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIfJ4iMClvTaqIYrMZNdro5oGSLk8LYG8awsuZyez7O5";
      users.steve = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMDFAQW9uPhDsi+CiCxfwon12iT0Earea6CznTniv1Ta steve@vermilion";
    };

    nixos = {pkgs, ...}: {
      boot = {
        kernelPackages = pkgs.linuxPackages_cachyos-lto-znver4;
        kernelModules = ["ntsync"];

        initrd.availableKernelModules = [
          "nvme"
          "xhci_pci"
          "ahci"
          "usb_storage"
          "usbhid"
          "sd_mod"
          # Wired NIC, for the initrd's SSH fallback (luks-ssh-unlock)
          "igc"
        ];
      };

      # The board's Intel I226-V (eno1) can drop off the PCIe bus while ASPM
      # L1 is on its link, a known I226 failure: the kernel logs "PCIe link
      # lost, device now detached" and wired networking stays down until a PCI
      # rescan or a reboot. Keep this one link out of L1; every other link
      # keeps ASPM. pcie_aspm=off wouldn't do it: it leaves the firmware's L1
      # as it is.
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x8086", ATTR{device}=="0x125c", ATTR{link/l1_aspm}="0"
      '';

      programs.gamescope.package = pkgs.gamescope_git;

      services.hardware.openrgb.motherboard = "amd";

      # GPU index specific to this machine's hardware layout.
      # See hardware/amdgpu.nix.
      programs.gamemode.settings.gpu.gpu_device = 1;

      # Only the VM (nixos-rebuild build-vm, …config.system.build.vm) gets
      # these. Its root is a fresh ext4 image: no impermanence wipe or btrfs
      # assertion, and no resume device (impermanence.vmRoot).
      virtualisation.vmVariant = {
        impermanence.vmRoot = true;
        virtualisation = {
          memorySize = 8192;
          cores = 4;
        };
      };
    };
  };
}
