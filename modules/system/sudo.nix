{
  den.aspects.sudo = {
    nixos.security.sudo.wheelNeedsPassword = false;

    darwin = {
      security.pam.services.sudo_local = {
        enable = true;
        touchIdAuth = true;
        watchIdAuth = true;
        # Touch ID inside tmux
        reattach = true;
      };
    };
  };
}
