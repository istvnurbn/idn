# The tailnet on semaphore's aspects, booted next to a client and a stand-in
# for the internet, each on its own VLAN:
#   client    vlan 1 (no route to vlan 2)
#   machine   vlans 1 and 2: headscale + Headplane (behind TLS, as Traefik
#             does on the real host), exit node, Docker with its forward
#             deny, atuin, and server-internet-facing's module lock
#   internet  vlan 2, its public addresses one hop past the machine's link
#             (an exit node never forwards to its own attached subnets)
# It asserts that
#   - both register with pre-auth keys, and the server keeps nodivert and its
#     exit-node offer after `tailscale up` (once tailscaled-set runs again),
#   - with the starting policy (headscale's policy is in its
#     database, and without one there's no internet through exit nodes) and
#     the exit node on, the client reaches the internet host over IPv4
#     and IPv6 past the forward deny, and loses it when turned off,
#   - the client's resolver is the one headscale read from its environment
#     (how the NextDNS profile stays out of the repo),
#   - Headplane serves its login page; atuin answers on loopback, with
#     registration closed and the v1 sync routes gone,
#   - Docker still creates networks and runs containers after kernel module
#     loading is locked,
#   - headscale, started without OIDC because the issuer (a stand-in served
#     by nginx) had no discovery document, gets it once the document shows
#     up, however late; a broken issuer gets one restart, not a loop.
#
#   nix build .#checks.x86_64-linux.vm-tailnet -L
{
  den,
  inputs,
  lib,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  vmTest = import ./_vm-test.nix {inherit inputs lib;};
  probe = import ./_probe-image.nix pkgs;
  name = "vm-tailnet";

  tls = pkgs.runCommand "tls" {nativeBuildInputs = [pkgs.openssl];} ''
    mkdir $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -days 365 -nodes \
      -out $out/cert.pem -keyout $out/key.pem -subj /CN=${name} -addext subjectAltName=DNS:${name}
  '';
  curl = "${pkgs.curl}/bin/curl --silent --fail --max-time 5";

  # PocketID's part: the discovery document is all headscale fetches at start
  issuer = "https://${name}/issuer";
  discovery = pkgs.writeText "openid-configuration" (builtins.toJSON {
    inherit issuer;
    authorization_endpoint = "${issuer}/authorize";
    token_endpoint = "${issuer}/token";
    jwks_uri = "${issuer}/jwks";
  });

  # The tailnet's first policy, as set in Headplane: every node reaches
  # every node, and the internet through the exit nodes
  policy = pkgs.writeText "policy.hujson" ''
    {
      "acls": [
        {"action": "accept", "src": ["*"], "dst": ["*:*", "autogroup:internet:*"]}
      ]
    }
  '';
in {
  den.hosts.x86_64-linux.${name} = lib.mkMerge [
    (vmTest {
      nodes.client = {
        virtualisation.vlans = [1];
        services.tailscale.enable = true;
        security.pki.certificateFiles = ["${tls}/cert.pem"];
      };
      nodes.internet = {
        virtualisation.vlans = [2];
        # Public-range addresses on a subnet the exit node isn't attached to:
        # tailscaled never forwards to RFC 1918 or to the exit node's own
        # links, and autogroup:internet leaves out RFC 1918 as well
        networking.interfaces.eth1 = {
          ipv4.addresses = [
            {
              address = "203.0.113.2";
              prefixLength = 24;
            }
          ];
          ipv6.addresses = [
            {
              address = "2001:db8:113::2";
              prefixLength = 64;
            }
          ];
        };
        networking.firewall.allowedTCPPorts = [80];
        systemd.services.web = {
          wantedBy = ["multi-user.target"];
          script = "exec ${pkgs.python3}/bin/python3 -m http.server 80 --bind :: --directory /etc";
        };
      };

      extraModules = [
        ({nodes, ...}: {
          networking.interfaces.eth2 = {
            ipv4.routes = [
              {
                address = "203.0.113.0";
                prefixLength = 24;
                via = nodes.internet.networking.primaryIPAddress;
              }
            ];
            ipv6.routes = [
              {
                address = "2001:db8:113::";
                prefixLength = 64;
                via = nodes.internet.networking.primaryIPv6Address;
              }
            ];
          };
          virtualisation = {
            vlans = [1 2];
            memorySize = 2048;
          };
          security.pki.certificateFiles = ["${tls}/cert.pem"];

          # Traefik's part on the real host: TLS in front of headscale
          services.nginx = {
            enable = true;
            virtualHosts.${name} = {
              onlySSL = true;
              sslCertificate = "${tls}/cert.pem";
              sslCertificateKey = "${tls}/key.pem";
              locations."/" = {
                proxyPass = "http://127.0.0.1:8080";
                proxyWebsockets = true;
              };
              # 404 until the test script writes the file
              locations."= /issuer/.well-known/openid-configuration".alias = "/run/issuer/openid-configuration";
            };
          };
          # OIDC as semaphore turns it on, which the test can't (no secrets
          # file); this is what turns headscale-oidc on
          services.headscale.settings.oidc = {
            inherit issuer;
            client_id = "headscale";
            client_secret_path = "${pkgs.writeText "oidc-secret" "secret"}";
            only_start_if_oidc_is_available = false;
          };
          # No internet here: headscale's own DERP and STUN instead of Tailscale's
          services.headscale.settings.derp = {
            urls = [];
            server = {
              enabled = true;
              region_id = 999;
              stun_listen_addr = "0.0.0.0:3478";
            };
          };
          networking.firewall = {
            allowedTCPPorts = [443];
            allowedUDPPorts = [3478];
          };

          # What sops renders into headscale.env on the real host
          systemd.services.headscale.environment.HEADSCALE_DNS_NAMESERVERS_GLOBAL = "192.0.2.53";
          # Headplane comes on with the host's secrets file, which the test
          # has none of: it brings its own cookie secret. A path string, not
          # the derivation: 26.11's Headplane module recurses into its
          # settings, and into a derivation's stdenv.
          services.headplane = {
            enable = lib.mkForce true;
            settings.server.cookie_secret_path = "${pkgs.writeText "cookie-secret" "01234567890123456789012345678901"}";
          };
        })
      ];

      testScript = {nodes, ...}: let
        internet4 = "203.0.113.2";
        internet6 = "2001:db8:113::2";
      in ''
        import datetime as dt
        import json

        start_all()
        machine.wait_for_unit("headscale.service")
        machine.wait_for_open_port(443)
        machine.wait_for_unit("docker.service")
        machine.wait_for_unit("disable-kernel-module-loading.service")

        with subtest("the forward deny is in place"):
            # Docker leaves FORWARD's policy alone when forwarding is already on
            # (it is, for the exit node), so DOCKER-USER is what closes it
            print(machine.succeed("iptables -w -S FORWARD"))
            for ipt in ["iptables", "ip6tables"]:
                assert machine.succeed(f"{ipt} -w -S DOCKER-USER").strip().endswith("-A DOCKER-USER -j DROP")

        with subtest("both register with pre-auth keys; the server keeps its flags"):
            machine.succeed("headscale users create test")
            key = json.loads(machine.succeed("headscale preauthkeys create --user 1 --reusable -o json"))["key"]
            up = f"tailscale up --login-server https://${name} --auth-key {key}"
            machine.succeed(up)
            # `up` resets what it isn't given; the set service puts it back
            machine.succeed("systemctl restart tailscaled-set.service")
            prefs = json.loads(machine.succeed("tailscale debug prefs"))
            assert prefs["NetfilterMode"] == 1, prefs
            assert "0.0.0.0/0" in (prefs["AdvertiseRoutes"] or []), prefs
            client.succeed(up)
            server = machine.succeed("tailscale ip -4").strip()
            client.wait_until_succeeds(f"tailscale ping {server}", timeout=dt.timedelta(seconds=60))

        with subtest("the client reaches the internet only through the exit node"):
            client.fail("${curl} http://${internet4}/")
            machine.succeed("headscale policy set -f ${policy}")
            machine.succeed("headscale nodes approve-routes --identifier 1 --routes 0.0.0.0/0,::/0")
            client.wait_until_succeeds(f"tailscale set --exit-node={server}", timeout=dt.timedelta(seconds=60))
            client.wait_until_succeeds("${curl} http://${internet4}/", timeout=dt.timedelta(seconds=60))
            client.wait_until_succeeds("${curl} 'http://[${internet6}]/'", timeout=dt.timedelta(seconds=60))
            client.succeed("tailscale set --exit-node=")
            client.wait_until_fails("${curl} http://${internet4}/", timeout=dt.timedelta(seconds=30))

        with subtest("the client's resolver comes from headscale's environment"):
            dns = client.succeed("tailscale dns status")
            assert "192.0.2.53" in dns and "nextdns" not in dns, dns

        with subtest("Headplane serves its login page"):
            machine.wait_until_succeeds("${curl} http://127.0.0.1:3000/admin/login", timeout=dt.timedelta(seconds=60))

        with subtest("atuin answers on loopback, closed to sign-ups, without v1 sync"):
            machine.wait_until_succeeds("${curl} http://127.0.0.1:8888/", timeout=dt.timedelta(seconds=60))
            code = "${pkgs.curl}/bin/curl -s -o /dev/null -w '%{http_code}'"
            register = machine.succeed(f"{code} -X POST -H 'Content-Type: application/json' -d '{{\"username\":\"u\",\"email\":\"u@example.com\",\"password\":\"secretpassword\"}}' http://127.0.0.1:8888/register")
            assert register.startswith("4"), register
            v1 = machine.succeed(f"{code} http://127.0.0.1:8888/sync/count")
            assert v1 == "404", v1

        with subtest("Docker makes networks and runs containers after the module lock"):
            assert machine.succeed("cat /proc/sys/kernel/modules_disabled").strip() == "1"
            machine.fail("journalctl -b | grep -E 'not supported, missing kernel module|Could not insert'")
            machine.succeed("docker load < ${probe}")
            machine.succeed("docker network create app")
            machine.succeed("docker run -d --pull never --name app --network app -p 127.0.0.1:8081:8080 probe:latest")
            machine.wait_until_succeeds("${curl} http://127.0.0.1:8081")
            machine.succeed("docker network create --internal sealed")
            machine.succeed("docker run -d --pull never --name sealed --network sealed probe:latest")
            ip = machine.succeed("docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' sealed").strip()
            machine.wait_until_succeeds(f"${curl} http://{ip}:8080")

        # headscale serves /oidc/callback only with OIDC: 400 bare, else 404
        callback = f"{code} http://127.0.0.1:8080/oidc/callback"

        with subtest("headscale gets OIDC once the issuer answers, however late"):
            # Up since boot without the discovery document, so without OIDC
            assert machine.succeed(callback) == "404"
            machine.succeed("systemctl is-active headscale-oidc.service")
            machine.succeed("install -D -m 644 ${discovery} /run/issuer/openid-configuration")
            machine.wait_until_succeeds(f"[ $({callback}) = 400 ]", timeout=dt.timedelta(seconds=60))
            machine.wait_until_succeeds("[ $(systemctl show -P ActiveState headscale-oidc.service) = inactive ]", timeout=dt.timedelta(seconds=60))
            machine.fail("test -e /run/headscale-oidc/restarted")

        with subtest("a broken issuer gets one restart, then headscale-oidc gives up"):
            # A document with no issuer: it answers, and headscale rejects it
            machine.succeed("echo '{}' > /run/issuer/openid-configuration")
            machine.succeed("systemctl restart headscale.service")
            machine.wait_until_succeeds("systemctl is-failed headscale-oidc.service", timeout=dt.timedelta(seconds=60))
            machine.succeed("systemctl is-active headscale.service")
            restarts = machine.succeed("journalctl -o cat -u headscale-oidc.service | grep -c 'restarting headscale'")
            assert restarts.strip() == "2", restarts  # one per subtest
      '';
    })
    {
      settings = {
        headscale = {
          domain = name;
          baseDomain = "tail.test";
        };
        tailscale.exitNode = true;
        docker.denyForwarded = true;
      };
    }
  ];

  den.aspects.${name}.includes = with den.aspects; [
    server-base
    server-internet-facing
    tailscale
    docker
    headscale
    atuin-server
  ];
}
