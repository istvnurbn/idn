{den, ...}: {
  den.aspects.hexley = {
    includes = with den.aspects; [
      nix-darwin
      darwin-defaults

      nix
      networking
      sudo
      openssh
      shell
      tailscale

      devel
      media-cli

      desktop-base
      fonts
      firefox
      helium
      tor
      media
      office
      claude
    ];

    # Published to the fleet's SSH roster (see system/openssh.nix)
    ssh-keys.users.steve = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG9mUymT0rLNsntCzJp7Na4Rwj9fAMgfh1oSYmXuRvRK steve@hexley";

    darwin.system = {
      startup.chime = false;

      defaults = {
        dock.persistent-apps = [
          "/Applications/Firefox.app"
          "/Applications/Proton Mail.app"
          "/System/Applications/Mail.app"
          "/System/Applications/Messages.app"
          "/System/Applications/Calendar.app"
          "/System/Applications/Notes.app"
          "/System/Applications/Reminders.app"
          "/System/Applications/Photos.app"
          "/Applications/Ghostty.app"
        ];
      };
    };
  };
}
