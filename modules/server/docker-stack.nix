# The host side of a docker repo that runs Traefik and Watchtower, the same on
# every server that has one (semaphore-docker, parallax-docker):
#
#   Traefik     on the host network as svc-proxy: ports from 80 up are
#               unprivileged, and its DNS-01 token and dashboard users
#   Watchtower  as svc-update: its Pushover URL, from the alerts aspect's keys
#
# Who may reach 80 and 443 differs, so the firewall stays with each host.
{
  den,
  lib,
  ...
}: {
  den.aspects.docker-stack = {
    # svc-proxy and svc-update, and the Pushover keys Watchtower sends with
    includes = with den.aspects; [service-users alerts];

    nixos = {
      config,
      host,
      ...
    }: let
      hostSecrets = import ../system/_host-secrets.nix host;
    in
      {
        # Docker gives a non-root container on the host network no
        # capabilities, so this is what lets Traefik bind 80 and 443. Below
        # 80, sshd's 22 among them, ports stay privileged.
        boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 80;
      }
      # Until the host's secrets file exists there is nothing to declare
      // lib.optionalAttrs hostSecrets.exists {
        sops.secrets = {
          # Traefik: DNS-01 token (zone-scoped) and the dashboard's htpasswd
          cloudflare-dns-token.owner = "svc-proxy";
          traefik-dashboard-users.owner = "svc-proxy";
        };
        # Watchtower's Pushover URL, read from the file by the container
        sops.templates.watchtower-url = {
          content = "pushover://shoutrrr:${config.sops.placeholder.pushover-token}@${config.sops.placeholder.pushover-user}/";
          owner = "svc-update";
        };
      };
  };
}
