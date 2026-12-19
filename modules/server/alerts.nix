# Alerts to Pushover for the servers, built from what NixOS already has: a
# curl script, a few timers and smartd's own hook. A check only messages
# when its state changes (state in /run/alerts), so a dead host is one
# notification, not one every five minutes.
#
#   disk space   hourly, every local disk at 85 % or more     (every host)
#   peer         every 5 min, the other server, over the tailnet and/or
#                its HTTPS front door; down after 2 failures   (settings)
#   certificates daily, under 14 days left (Traefik renews at 30, so this
#                only fires when renewal is broken)            (settings)
#   SMART        smartd's warnings, as they happen             (settings)
#
# Failed container updates are Watchtower's to report (docker repos).
# The Pushover app token and user key come from secrets/<host>.yaml: until
# the host has that file there's no one to tell, and no check runs.
{lib, ...}: {
  den.aspects.alerts = {
    settings = {
      peer = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "semaphore";
        description = "Tailnet name of the host to watch, checked with tailscale ping";
      };
      peerUrl = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "https://example.com";
        description = "URL that must answer while the watched host is up";
      };
      certHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        example = ["example.com"];
        description = "Names whose certificate on port 443 must have 14 days left";
      };
      smart = lib.mkEnableOption "SMART monitoring of the host's disks (not on VMs)";
    };

    nixos = {
      config,
      host,
      lib,
      pkgs,
      ...
    }: let
      cfg = host.settings.alerts;
      hostSecrets = import ../system/_host-secrets.nix host;

      # Declared at the bottom once the secrets file exists; vm-alerts
      # declares its own
      secrets = config.sops.secrets;
      enabled = secrets ? pushover-token && secrets ? pushover-user;

      # curl reads the credentials from sops-nix's files itself, so they
      # never show up in argv. PUSHOVER_API only exists for the VM test.
      pushover = pkgs.writeShellApplication {
        name = "pushover";
        runtimeInputs = [pkgs.curl];
        text = ''
          curl -fsS --retry 3 --max-time 20 -o /dev/null \
            -F "token=<${secrets.pushover-token.path}" \
            -F "user=<${secrets.pushover-user.path}" \
            --form-string "title=${host.name}: $1" \
            --form-string "message=''${2:-$1}" \
            --form-string "priority=''${3:-0}" \
            "''${PUSHOVER_API:-https://api.pushover.net/1/messages.json}"
        '';
      };

      check = name: startAt: runtimeInputs: text: {
        inherit startAt;
        serviceConfig = {
          Type = "oneshot";
          RuntimeDirectory = "alerts";
          RuntimeDirectoryPreserve = true;
          ExecStart = lib.getExe (pkgs.writeShellApplication {
            name = "alert-${name}";
            runtimeInputs = [pushover] ++ runtimeInputs;
            inherit text;
          });
        };
      };
    in
      {
        systemd.services = lib.mkIf enabled {
          alert-disk = check "disk" "hourly" [pkgs.coreutils pkgs.systemd] ''
            # One line per filesystem, however many subvolumes it's mounted as
            df --output=source,pcent,target -t btrfs -t ext4 -t vfat -t xfs |
              tail -n +2 | sort -u -k1,1 |
              while read -r source pcent target; do
                state=/run/alerts/disk-$(systemd-escape "$source")
                if (( ''${pcent%\%} >= 85 )); then
                  [[ -e $state ]] || { pushover "Disk $target is $pcent full" "$source" && touch "$state"; }
                elif [[ -e $state ]]; then
                  pushover "Disk $target is back to $pcent" "$source" && rm "$state"
                fi
              done
          '';

          alert-peer = lib.mkIf (cfg.peer != null || cfg.peerUrl != null) (check "peer" "*:0/5" [pkgs.curl config.services.tailscale.package] ''
            name=${lib.escapeShellArg (toString (lib.findFirst (x: x != null) "" [cfg.peer cfg.peerUrl]))}
            fails=/run/alerts/peer-fails
            down=/run/alerts/peer-down

            up=true
            ${lib.optionalString (cfg.peer != null) ''
              # Any pong counts, relayed or direct: by default tailscale ping
              # fails when no direct path forms, even if DERP answers every ping
              tailscale ping -c 3 --until-direct=false --timeout 10s ${lib.escapeShellArg cfg.peer} >/dev/null 2>&1 || up=false
            ''}
            ${lib.optionalString (cfg.peerUrl != null) ''
              curl -fsS --max-time 15 -o /dev/null ${lib.escapeShellArg cfg.peerUrl} || up=false
            ''}

            if $up; then
              rm -f "$fails"
              if [[ -e $down ]]; then pushover "$name is back up" && rm "$down"; fi
            else
              n=$(( $(cat "$fails" 2>/dev/null || echo 0) + 1 ))
              echo "$n" >"$fails"
              if (( n >= 2 )) && [[ ! -e $down ]]; then
                pushover "$name is down" "No answer $n checks in a row" 1 && touch "$down"
              fi
            fi
          '');

          alert-certs = lib.mkIf (cfg.certHosts != []) (check "certs" "daily" [pkgs.openssl pkgs.coreutils] ''
            # shellcheck disable=SC2043 # one name is a valid list
            for name in ${lib.escapeShellArgs cfg.certHosts}; do
              state=/run/alerts/cert-$name
              if echo | timeout 20 openssl s_client -connect "$name:443" -servername "$name" 2>/dev/null |
                openssl x509 -noout -checkend 1209600 >/dev/null 2>&1; then
                if [[ -e $state ]]; then pushover "Certificate for $name is fine again" && rm "$state"; fi
              elif [[ ! -e $state ]]; then
                pushover "Certificate for $name" "Expires within 14 days, or couldn't be checked" && touch "$state"
              fi
            done
          '');
        };

        services.smartd = lib.mkIf (enabled && cfg.smart) {
          enable = true;
          # Off, so the module adds none of its own notifiers and our -M exec counts
          notifications.wall.enable = false;
          defaults.autodetected = "-a -m <nomailer> -M exec ${lib.getExe (pkgs.writeShellApplication {
            name = "alert-smart";
            runtimeInputs = [pushover];
            text = ''pushover "SMART: $SMARTD_DEVICESTRING" "$SMARTD_MESSAGE" 1'';
          })}";
        };
      }
      // lib.optionalAttrs hostSecrets.exists {
        sops.secrets = {
          pushover-token = {};
          pushover-user = {};
        };
      };
  };
}
