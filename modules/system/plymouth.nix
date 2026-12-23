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

        # 2, not 3: amdgpu logs "Overdrive is enabled" as critical (level 2) just
        # before Plymouth starts, and 3 would print it over the splash. Critical
        # messages still reach the journal; alerts and panics still show here.
        consoleLogLevel = 2;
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
