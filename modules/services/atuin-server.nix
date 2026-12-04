# Atuin's sync server, for shell history across the fleet. It listens on
# 127.0.0.1:8888 only; the host's reverse proxy publishes it. Its database is
# a local PostgreSQL reached over the Unix socket with peer auth, so there's
# no password to keep.
#
# Registration stays closed. To add an account, open it for one evening
# without a rebuild, then revert:
#   sudo systemctl edit --runtime atuin   # [Service] Environment=ATUIN_OPEN_REGISTRATION=true
{
  den.aspects.atuin-server = {
    nixos = {
      services.atuin.enable = true;
      # Clients sync records (`[sync] records = true`), so the legacy history
      # routes go
      systemd.services.atuin.environment.ATUIN_SYNC_V1_ENABLED = "false";
    };

    # The database. atuin itself runs with DynamicUser and keeps no state.
    persist.directories = [
      {
        directory = "/var/lib/postgresql";
        user = "postgres";
        group = "postgres";
        mode = "0750";
      }
    ];
  };
}
