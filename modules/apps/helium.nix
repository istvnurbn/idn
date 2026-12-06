{inputs, ...}: {
  flake-file.inputs = {
    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      # The overlay hands over the flake's own build, made with this nixpkgs:
      # unstable, like the hosts that have helium (vermilion, hexley)
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.utils.follows = "flake-utils";
    };
  };

  den.aspects.helium = {
    os = {pkgs, ...}: {
      nixpkgs.overlays = [inputs.helium.overlays.default];

      environment.systemPackages = with pkgs; [
        helium
      ];
    };

    nixos = {
      environment.sessionVariables = {
        NIXOS_OZONE_WL = 1;
        ELECTRON_OZONE_PLATFORM_HINT = "auto";
      };
    };

    persistHome = {
      directories = [
        ".config/net.imput.helium"
      ];
    };
  };
}
