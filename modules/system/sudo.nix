{
  den.aspects.sudo = {
    nixos.security.sudo.wheelNeedsPassword = false;

    darwin = {
      security.pam.services.sudo_local = {
        enable = true;
        touchIdAuth = true;
        # Use Apple Watch for sudo authentication, for devices without Touch ID or laptops with lids closed.
        watchIdAuth = true;
        # Fixes Touch ID for sudo not working inside tmux and screen
        reattach = true;
      };
    };
  };
}
