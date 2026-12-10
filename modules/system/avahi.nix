{
  den.aspects.avahi.nixos = {options, ...}: {
    services.avahi =
      {
        enable = true;
        openFirewall = true;
        nssmdns4 = true;
      }
      # TODO(NC-27): every release iDN runs has services.avahi.settings; set
      # settings.publish unconditionally and drop this fallback.
      // (
        if options.services.avahi ? settings
        then {
          settings.publish = {
            disable-publishing = false;
            publish-addresses = true;
          };
        }
        else {
          publish = {
            enable = true;
            addresses = true;
          };
        }
      );
  };
}
