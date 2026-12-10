{inputs, ...}: let
  # Declared once and shared: nix-homebrew uses `taps` for Nix-store-based
  # tap management, and nix-darwin's homebrew module reads the tap names
  # from it to keep its Brewfile in sync. Reading it back via
  # `den.aspects...` instead leaks den's internal bookkeeping keys
  # (`_`, `__provider`) into the list.
  taps = {
    "homebrew/homebrew-core" = inputs.homebrew-core;
    "homebrew/homebrew-cask" = inputs.homebrew-cask;
  };
in {
  flake-file.inputs = {
    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };

    # brew itself, moved with the taps by `just update`: nix-homebrew's own
    # tag pin lags homebrew-core, whose formulas use new brew DSL (e.g.
    # `manifest_sha256`, 2026-11) as soon as brew main has it.
    brew-src = {
      url = "github:Homebrew/brew";
      flake = false;
    };

    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };

    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
  };

  den.aspects.nix-homebrew.darwin = {config, ...}: {
    imports = [
      inputs.nix-homebrew.darwinModules.nix-homebrew
    ];

    nix-homebrew = {
      enable = true;

      # User owning the Homebrew prefix: the Mac's primary user, which den sets
      user = config.system.primaryUser;

      # nix-homebrew names it after its own lock's tag; brew-src follows main
      package = inputs.brew-src // {name = "brew-${inputs.brew-src.shortRev}";};

      inherit taps;

      mutableTaps = false;
    };

    homebrew = {
      enable = true;

      taps = builtins.attrNames taps;

      global.autoUpdate = false;

      onActivation = {
        autoUpdate = false;

        # Packages installed outside of nix-darwin will be zapped
        cleanup = "zap";

        upgrade = false;
      };
    };

    environment = {
      variables = {
        HOMEBREW_NO_ANALYTICS = "1";

        HOMEBREW_NO_INSECURE_REDIRECT = "1";

        HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS = "1";
      };
    };
  };
}
