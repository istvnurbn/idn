{inputs, ...}: {
  den.aspects.nix = {
    os = {pkgs, ...}: {
      nix = {
        channel.enable = false;

        settings = {
          builders-use-substitutes = true;

          experimental-features = [
            "nix-command"
            "flakes"
          ];

          warn-dirty = false;

          commit-lock-file-summary = "chore: update flake.lock";

          # From https://jackson.dev/post/nix-reasonable-defaults/
          connect-timeout = 5;
          min-free = 128000000;
          max-free = 1000000000;
          fallback = true;

          substituters = [
            "https://nix-community.cachix.org"
          ];

          trusted-public-keys = [
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          ];
        };

        # One optimiser for both OSes: nix-darwin refuses auto-optimise-store
        # on Nix versions where it can corrupt the store.
        optimise.automatic = true;

        # `nix shell idn#<pkg>` / `idn#unstable.<pkg>`: stable and unstable with
        # this repo's nixpkgs config, on every host, whether or not it uses
        # pkgs.unstable. Plain `nixpkgs#` stays the stock flake.
        # The pinned copy leaves out Picard.ini. Nix reads tracked files from
        # the work tree and skips git filters, so the live file's MusicBrainz
        # login would otherwise sit in every system closure.
        registry.idn.to = {
          type = "path";
          path = builtins.path {
            name = "source";
            path = inputs.self;
            filter = path: _: path != "${inputs.self}/modules/steve/dotfiles/config/MusicBrainz/Picard.ini";
          };
        };
      };

      environment = {
        variables = {
          NH_FLAKE = "$HOME/idn";
        };

        systemPackages = with pkgs; [
          nixd
          alejandra
        ];
      };

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = "backup";
      };
    };

    nixos = {
      # NixOS only: macOS's wheel is just root, and @admin would skip sudo's password.
      nix.settings.trusted-users = ["@wheel"];

      programs = {
        nh = {
          enable = true;
          clean.enable = true;
          clean.extraArgs = "--keep-since 7d --keep 3";
        };

        nix-ld.enable = true;
      };
    };

    darwin = {
      config,
      pkgs,
      ...
    }: {
      environment.systemPackages = with pkgs; [
        nh
      ];

      # TODO(NC-27): nix-darwin has programs.nh now; set programs.nh.clean in `os`
      # and drop this daemon and the nh package above.
      launchd.daemons.nh-clean = {
        command = "${pkgs.nh}/bin/nh clean all --keep-since 7d --keep 3";
        path = [config.nix.package];
        serviceConfig = {
          RunAtLoad = false;
          StartCalendarInterval = [
            {
              Weekday = 7;
              Hour = 3;
              Minute = 15;
            }
          ];
        };
      };
    };
  };
}
