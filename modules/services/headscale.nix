# headscale, the tailnet's coordination server, and Headplane, its web UI,
# native on the host that serves them (semaphore). Both listen on 127.0.0.1
# only: the host's reverse proxy (Traefik, from its docker repo) publishes
# https://<domain>, with Headplane under /admin.
#
# Logins go through PocketID (OIDC) once the issuer and client IDs are set in
# hosts.nix and the host's secrets file exists. Pre-auth keys work either way:
#   sudo headscale users create <name>
#   sudo headscale preauthkeys create --user <id> --expiration 1h
#
# The policy lives in the database: Headplane edits who may use the exit
# nodes and routes, with no rebuild. Clients get MagicDNS names under
# <baseDomain> and NextDNS as their resolver.
{
  den,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
  optionalStr = description:
    mkOption {
      type = types.nullOr types.str;
      default = null;
      inherit description;
    };
in {
  den.aspects.headscale = {
    # pkgs.unstable, for headscale's package below
    includes = [den.aspects.unstable];

    settings = {
      domain = mkOption {
        type = types.str;
        example = "headscale.example.com";
        description = "Public name of headscale (and of Headplane, under /admin)";
      };
      baseDomain = mkOption {
        type = types.str;
        example = "tail.example.com";
        description = "MagicDNS domain: every node is <hostname>.<baseDomain>";
      };
      issuer = optionalStr "OIDC issuer URL (PocketID); null leaves pre-auth keys as the only login";
      headscaleClientId = optionalStr "PocketID client ID of headscale (not a secret)";
      headplaneClientId = optionalStr "PocketID client ID of Headplane (not a secret)";
    };

    nixos = {
      config,
      host,
      lib,
      pkgs,
      ...
    }: let
      cfg = host.settings.headscale;
      hostSecrets = import ../system/_host-secrets.nix host;
      # sops-nix's default paths; declared below once the secrets file exists
      secret = name: "/run/secrets/${name}";
      oidc = clientId: hostSecrets.exists && cfg.issuer != null && clientId != null;
      secrets = [
        "headscale-oidc-secret"
        "headplane-cookie-secret"
        "headplane-oidc-secret"
        "headplane-api-key"
        "nextdns-doh"
      ];
    in
      lib.mkMerge ([
          {
            services.headscale = {
              # 127.0.0.1:8080. Metrics stay on 127.0.0.1:9090, and the remote
              # gRPC API is off (it needs TLS or grpc_allow_insecure).
              enable = true;
              # 0.29.8 sends each peer its own capability version (#3724). With
              # 0.29.7, a Tailscale 1.106+ client sees every peer as 1.106 and
              # sends hybrid post-quantum handshakes that older peers (1.104)
              # drop: no tunnel. shortcut: unstable's headscale; drop this once
              # the stable release ships 0.29.8 or newer.
              package = pkgs.unstable.headscale;
              settings = {
                server_url = "https://${cfg.domain}";
                policy.mode = "database";
                # Prefixes, SQLite and Tailscale's public DERP map are the
                # module's defaults; the embedded DERP server stays off.
                dns = {
                  base_domain = cfg.baseDomain;
                  # NextDNS without a profile. The profile's URL is a secret:
                  # HEADSCALE_DNS_NAMESERVERS_GLOBAL in headscale.env replaces
                  # this list.
                  nameservers.global = ["https://dns.nextdns.io/"];
                };
                oidc = lib.mkIf (oidc cfg.headscaleClientId) {
                  inherit (cfg) issuer;
                  client_id = cfg.headscaleClientId;
                  client_secret_path = secret "headscale-oidc-secret";
                  # PocketID only sends group claims for this scope; the
                  # group list keeps people's addresses out of this repo
                  scope = ["openid" "profile" "email" "groups"];
                  allowed_groups = ["tailnet"];
                  pkce.enabled = true;
                  # Start without OIDC rather than not at all, so pre-auth
                  # keys still work while PocketID is down
                  only_start_if_oidc_is_available = false;
                };
              };
            };

            # PocketID runs in Docker on the same host and comes up after
            # headscale at boot, and headscale only sets OIDC up when it starts.
            # So wait up to two minutes for the issuer, then start anyway. If
            # it was down, `systemctl restart headscale` brings OIDC back.
            systemd.services.headscale = lib.mkIf (oidc cfg.headscaleClientId) {
              after = ["docker.service"];
              serviceConfig = {
                ExecStartPre = "-${lib.getExe pkgs.curl} -fsS -o /dev/null --retry 30 --retry-delay 4 --retry-max-time 120 --retry-all-errors ${cfg.issuer}/.well-known/openid-configuration";
                TimeoutStartSec = "3min";
              };
            };

            services.headplane = {
              # 127.0.0.1:3000, runs as the headscale user. It reads headscale's
              # config (read-only from the store) and talks to its API.
              enable = true;
              settings = {
                server = {
                  base_url = "https://${cfg.domain}";
                  cookie_secret_path = secret "headplane-cookie-secret";
                };
                # An API key from `headscale apikeys create`, made after install.
                # OIDC logins need it; the API-key login form stays as the fallback.
                headscale.api_key_path = lib.mkIf hostSecrets.exists (secret "headplane-api-key");
                oidc = lib.mkIf (oidc cfg.headplaneClientId) {
                  inherit (cfg) issuer;
                  client_id = cfg.headplaneClientId;
                  client_secret_path = secret "headplane-oidc-secret";
                  use_pkce = true;
                };
              };
            };
          }
        ]
        # Until the host's secrets file exists there is nothing to declare
        ++ lib.optional hostSecrets.exists {
          sops.secrets = lib.genAttrs secrets (_: {
            owner = "headscale";
            restartUnits = ["headscale.service" "headplane.service"];
          });
          sops.templates."headscale.env" = {
            content = "HEADSCALE_DNS_NAMESERVERS_GLOBAL=${config.sops.placeholder.nextdns-doh}\n";
            owner = "headscale";
            restartUnits = ["headscale.service"];
          };
          systemd.services.headscale.serviceConfig.EnvironmentFile = config.sops.templates."headscale.env".path;
        });

    persist.directories = [
      {
        directory = "/var/lib/headscale";
        user = "headscale";
        group = "headscale";
        mode = "0750";
      }
      {
        directory = "/var/lib/headplane";
        user = "headscale";
        group = "headscale";
        mode = "0750";
      }
    ];
  };
}
