{
  den.aspects.avahi.nixos = {
    services.avahi = {
      enable = true;
      openFirewall = true;
      nssmdns4 = true;
      settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
      };
    };
  };
}
