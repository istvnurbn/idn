{
  den.aspects.plymouth = {
    nixos = {pkgs, ...}: {
      boot = {
        plymouth = {
          enable = true;
          theme = "nixos-bgrt";
          themePackages = with pkgs; [
            nixos-bgrt-plymouth
          ];
        };

        consoleLogLevel = 3;
        kernelParams = [
          "quiet"
          "udev.log_level=3"
          "systemd.show_status=auto"
        ];
        # It's still possible to open the bootloader list by pressing any key
        # It will just not appear on screen unless a key is pressed
        loader.timeout = 0;
      };
    };
  };
}
