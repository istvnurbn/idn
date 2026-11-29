{den, ...}: {
  den.aspects.media = {
    # services.flatpak.packages below comes from the nix-flatpak module
    includes = [den.aspects.flatpak];

    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        gimp
        picard
        vlc
        audacious
      ];

      services.flatpak.packages = [
        "com.jeffser.Nocturne"
      ];

      # Picard uses its "Move files to" folder literally: no ~ or $HOME, and a
      # relative path is taken from each file's own folder. Aliasing /Users to
      # /home lets a Picard.ini shared with a Mac name one folder for both:
      # /Users/<user>/Music.
      systemd.tmpfiles.rules = ["L /Users - - - - /home"];
    };

    darwin = {
      homebrew.casks = [
        "affinity"
        "calibre"
        "gimp"
        "iina"
        "imageoptim"
        "musicbrainz-picard"
        "spotify"
      ];
    };

    persistHome = {
      directories = [
        ".config/audacious"
        ".config/GIMP"
        ".config/MusicBrainz"
        ".config/vlc"
        ".var/app/com.jeffser.Nocturne"
      ];
    };
  };
}
