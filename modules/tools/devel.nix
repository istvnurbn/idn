{
  den.aspects.devel = {
    os = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        gawk
        helix
        just-lsp
        jq
        lazygit
        gh
        hugo
      ];
    };

    persistHome = {
      directories = [
        ".config/gh"
      ];
    };
  };
}
