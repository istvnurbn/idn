{lib, ...}: {
  den.aspects.boot = {
    nixos.boot = {
      loader = {
        systemd-boot = {
          enable = true;
          configurationLimit = 3;
          memtest86 = {
            enable = true;
            sortKey = "o_memtest86";
          };
          netbootxyz = {
            enable = true;
            sortKey = "o_netbootxyz";
          };
        };
        efi.canTouchEfiVariables = true;
      };

      tmp.cleanOnBoot = lib.mkDefault true;
    };
  };
}
