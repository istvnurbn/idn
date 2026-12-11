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
# nodes and routes, with no rebuild.
{lib, ...}: let
  inherit (lib) mkOption types;
  optionalStr = description:
    mkOption {
      type = types.nullOr types.str;
      default = null;
      inherit description;
    };
in {
  den.aspects.headscale = {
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
      # Declared below once the secrets file exists, so read only behind
      # hostSecrets.exists
      secret = name: config.sops.secrets.${name}.path;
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
              # 127.0.0.1:8080. The remote gRPC API is off (it needs TLS or
              # grpc_allow_insecure).
              enable = true;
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
                  # keys still work while PocketID is down; headscale-oidc
                  # below brings OIDC in once PocketID answers
                  only_start_if_oidc_is_available = false;
                };
              };
            };

            # PocketID runs in Docker on the same host and comes up after
            # headscale at boot, and headscale sets OIDC up only when it
            # starts. So this unit runs after every start of headscale (and
            # stops with it): if headscale came up without OIDC, it waits for
            # the issuer as long as it takes, then restarts headscale. Read
            # from headscale's own settings, so vm-tailnet can turn it on.
            systemd.services.headscale-oidc = let
              hs = config.services.headscale;
              inherit (hs.settings.oidc) issuer;
            in
              lib.mkIf (issuer != "") {
                description = "Restart headscale once its OIDC issuer answers";
                wantedBy = ["headscale.service"];
                after = ["headscale.service"];
                partOf = ["headscale.service"];
                serviceConfig = {
                  # Keeps the marker below when the restart, through partOf,
                  # stops this unit too
                  RuntimeDirectory = "headscale-oidc";
                  RuntimeDirectoryPreserve = true;
                  ExecStart = lib.getExe (pkgs.writeShellApplication {
                    name = "headscale-oidc";
                    runtimeInputs = [pkgs.coreutils pkgs.curl config.systemd.package];
                    text = ''
                      restarted=$RUNTIME_DIRECTORY/restarted

                      # headscale serves /oidc/callback only with OIDC set up: a
                      # bare request gets 400, and 404 without it. Ask until it
                      # answers, as it may still be starting.
                      until code=$(curl -s -o /dev/null --max-time 10 -w '%{http_code}' http://${hs.address}:${toString hs.port}/oidc/callback); do
                        sleep 2
                      done
                      if [[ $code != 404 ]]; then
                        rm -f "$restarted"
                        exit 0
                      fi

                      # One restart in a row. Still no OIDC after it means
                      # something else is wrong (the client settings, the
                      # issuer's discovery document), and restarting again would
                      # loop until systemd's start limit stops headscale.
                      if [[ -e $restarted ]]; then
                        echo "headscale has no OIDC after a restart; not restarting it again" >&2
                        exit 1
                      fi

                      echo "headscale started without OIDC; waiting for ${issuer}"
                      until curl -fs -o /dev/null --max-time 10 ${lib.escapeShellArg "${issuer}/.well-known/openid-configuration"}; do
                        sleep 5
                      done
                      echo "The issuer answers: restarting headscale to set OIDC up"
                      touch "$restarted"
                      systemctl try-restart --no-block headscale.service
                    '';
                  });
                };
              };

            services.headplane = {
              # 127.0.0.1:3000, runs as the headscale user. It reads headscale's
              # config (read-only from the store) and talks to its API.
              # It won't start without its cookie secret (the module asserts
              # one is set), so it comes on with the host's secrets file.
              enable = hostSecrets.exists;
              settings = {
                server = {
                  base_url = "https://${cfg.domain}";
                  cookie_secret_path = lib.mkIf hostSecrets.exists (secret "headplane-cookie-secret");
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
