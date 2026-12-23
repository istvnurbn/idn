{
  config,
  den,
  inputs,
  lib,
  ...
}: {
  flake-file.inputs = {
    flake-file.url = "github:denful/flake-file/v0.7.0";
    den.url = "github:denful/den/v0.21.0";
  };

  imports = [
    (inputs.flake-file.flakeModules.dendritic or {})
    (inputs.den.flakeModules.dendritic or {})
  ];

  den = {
    # An aspect or host key that nothing declares stops evaluation. Without
    # this den drops it silently: a misspelt persistHome would build, and the
    # next boot would wipe that folder.
    schema.aspect.isStrict = true;
    schema.host.isStrict = true;

    schema.user.classes = lib.mkDefault ["homeManager"];
    # Host aspects' homeManager and persistHome reach every user.
    # Without it impermanence keeps none of a user's home paths.
    schema.user.includes = [den.batteries.host-aspects];

    # Aspects declare typed `settings`; hosts set them in hosts.nix.
    # See guides/aspect-settings in den's docs.
    reservedKeys = ["settings"];
    schema.host = {
      imports = [
        {
          options.settings = lib.mkOption {
            type = import ./_settings-type.nix {inherit den lib;};
            default = {};
            description = "Per-aspect typed settings";
          };
        }
      ];

      # Hosts take what their users hand them through provides.to-hosts
      # (steve.nix). Explicit, because den stops doing it by default in the
      # release planned for 2027-01-01 (den #694).
      includes = [
        den.batteries.mutual-provider
        # Every macOS host: without it nix-darwin ignores homebrew.casks
        den.aspects.nix-homebrew
      ];
    };

    default = {
      darwin = {
        system.stateVersion = 6;
        # darwin-version --configuration-revision: the commit hexley runs
        system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
        # Every host, with or without the nix aspect; pkgs.unstable copies it
        nixpkgs.config = config.idn.nixpkgsConfig;
      };
      homeManager.home.stateVersion = "26.05";
      nixos = {
        nixpkgs.config = config.idn.nixpkgsConfig;
        # Hosts installed on a later release override this in their aspect
        system.stateVersion = lib.mkDefault "26.05";
        # nixos-version --configuration-revision: the commit a host runs, so
        # a deploy (just deploy) can be checked against main
        system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
        users.mutableUsers = false;
        # Hungarian keyboard on every console, including the initrd's
        # passphrase prompt and VM windows
        console.keyMap = "hu";
      };

      includes = [
        # Automatically sets home.username, home.homeDirectory, users.users.<name>
        den.batteries.define-user
        # Makes user admin (wheel and networkmanager)
        den.batteries.primary-user
        # Sets shell for user at OS and HM level; steve/dotfiles.nix turns
        # the HM half off for steve
        (den.batteries.user-shell "zsh")
        den.batteries.hostname
        # flake inputs with the system pre-selected
        den.batteries.inputs'
      ];
    };
  };
}
