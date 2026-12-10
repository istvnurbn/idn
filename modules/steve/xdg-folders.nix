{
  den.aspects.xdg-folders = {
    homeManager = {
      xdg.userDirs = {
        enable = true;
        createDirectories = true;

        publicShare = null;
        templates = null;
      };
      home.file."temp/.create".text = "";
    };

    persistHome = {
      directories = [
        "Desktop"
        "Documents"
        "Downloads"
        "Music"
        "Pictures"
        "Videos"
      ];
    };
  };
}
