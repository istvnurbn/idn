{
  den.aspects.dotfiles = {
    homeManager = {
      config,
      lib,
      ...
    }: let
      dotsLink = path:
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/idn/modules/steve/dotfiles/${path}";

      linkedPaths = [
        ".abcde.conf"
        ".gitconfig"
        ".zshrc"

        # Claude Code writes settings.json in place, so the link survives; never
        # link plugins/installed_plugins.json, which every plugin update swaps for
        # a new file, cutting the link.
        ".claude/settings.json"
        ".claude/skills/caveman-commit/SKILL.md"

        ".config/atuin"
        ".config/btop/themes/catppuccin_mocha.theme"
        ".config/dtop"
        ".config/ghostty"
        ".config/helix"
        ".config/lazygit"
        ".config/mc/ini"
        # Picard writes it in place (QSaveFile follows the link). Keep paths
        # in it in the /Users/steve form, which NixOS aliases (apps/media.nix);
        # each machine's own lines stay out of git (picard-ini-filter.sh), and
        # its plugins come from steve/picard-settings.nix.
        ".config/MusicBrainz/Picard.ini"
        ".config/scopebuddy"
        ".config/zed"

        ".local/share/mc/skins/catppuccin.ini"
      ];
    in {
      # zsh reads the linked ~/.zshrc alone, so home-manager's zsh stays off,
      # though user-shell "zsh" turns it on (dendritic.nix). On, its .zshrc
      # adds a second compinit and its own history options, and xdg.enable
      # would move zsh to ~/.config/zsh (ZDOTDIR), past the link. Off, zsh
      # skips home.sessionVariables: set variables in environment.variables.
      programs.zsh.enable = lib.mkForce false;

      home.file = lib.genAttrs linkedPaths (path: {
        source = dotsLink (lib.removePrefix "." path);
      });
    };
  };
}
