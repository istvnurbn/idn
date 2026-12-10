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
      home.file =
        lib.genAttrs linkedPaths (path: {
          source = dotsLink (lib.removePrefix "." path);
        })
        // {
          # TODO(NC-30): stop fighting home-manager's zsh: source this file from
          # programs.zsh.initContent, or don't enable home-manager's zsh for steve.
          # Keep this key as "./.zshrc", not ".zshrc": home-manager's own
          # zsh integration (enabled via user-shell "zsh") writes to that
          # same key. Matching it exactly lets our file win instead of the
          # two silently fighting over the same file on disk.
          "./.zshrc".source = dotsLink "zshrc";
        };
    };
  };
}
