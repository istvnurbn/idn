{
  den.aspects.devel = {
    os = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        gawk
        helix
        just-lsp
        jq
        lazygit
      ];
    };

    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        gh
        hugo
      ];
    };

    # TODO(NC-27): hexley is on nixpkgs-unstable, whose cache has gh and hugo for
    # aarch64-darwin; move them to `os` and drop these brews.
    darwin.homebrew.brews = [
      "gh"
      "hugo"
    ];

    persistHome = {
      directories = [
        ".config/gh"
      ];
    };
  };
}
