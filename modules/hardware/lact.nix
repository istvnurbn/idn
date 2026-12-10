{
  den.aspects.lact = {
    nixos = {
      services.lact.enable = true;
    };

    persist = {
      directories = [
        "/etc/lact"
      ];
    };
  };
}
