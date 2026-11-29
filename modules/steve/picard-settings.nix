{
  # Picard 3 plugins, the same on every host with Picard. Each is linked where
  # Picard's own installer would clone it, under the same <name>_<uuid> folder
  # name; Picard.ini (dotfiles.nix) records which ones are enabled. Picard
  # loads a plugin folder without .git, but its update check fails on one, so
  # Picard.ini turns that check off. To add a plugin, try it from Picard's
  # plugin dialog, then pin it here. To remove one, delete it here: Picard's
  # Uninstall only turns it off, and the next switch links the folder again.
  den.aspects.steve.provides.picard-settings.homeManager = {
    lib,
    pkgs,
    ...
  }: let
    plugins = {
      keep_only_tags_910bba9b-6259-43ac-9ceb-c8d2b6908c18 = pkgs.fetchFromGitHub {
        owner = "rdswift";
        repo = "picard-plugin-keep-only-tags";
        tag = "v1.3.1";
        hash = "sha256-uIwR3wyoUXHOlbUbADHir/GEbT1MVnOnWZi5mCgVMK4=";
      };
      remove_matched_albums_63c024d9-183b-4dbb-b31e-b6b4db7af439 = pkgs.fetchFromGitHub {
        owner = "rdswift";
        repo = "picard-plugin-remove-matched-albums";
        tag = "v1.0.0";
        hash = "sha256-TmRMU9p9KVF0nYCj4GKL3TE2CKfqvvQpykGAV1tCkFc=";
      };
    };

    # Qt's AppDataLocation for MusicBrainz/Picard, plus Picard's "plugins3"
    pluginDir =
      if pkgs.stdenv.hostPlatform.isDarwin
      then "Library/Application Support/MusicBrainz/Picard/plugins3"
      else ".local/share/MusicBrainz/Picard/plugins3";
  in {
    home.file = lib.mapAttrs' (name: source: lib.nameValuePair "${pluginDir}/${name}" {inherit source;}) plugins;
  };
}
