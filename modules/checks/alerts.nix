# Alerts VM test (server/alerts.nix): the client plays Pushover's API and
# a watched peer. It asserts that a disk over 85 % sends one alert, not one
# per run, and one more when it's fine again; that a peer is reported down
# only after two failed checks, once, and back up when it answers again,
# and that a peer that answers only through DERP counts as up (the client
# coordinates a tailnet with headscale's own DERP, and the machine drops
# direct UDP from it, as after an ISP reconnect);
# that a certificate that can't be checked alerts once, and once more when
# it's fine; and that the credentials come from the secrets file, through
# sops-nix. SMART needs real disks, so it isn't run here.
#
#   nix build .#checks.x86_64-linux.vm-alerts -L
{
  den,
  inputs,
  lib,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  vmTest = import ./_vm-test.nix {inherit inputs lib;};

  # The test's secrets file: Pushover's credentials, encrypted at build time
  # to a throwaway age key, for sops-nix to decrypt at boot as on a host
  ageKey = pkgs.runCommand "age-key" {nativeBuildInputs = [pkgs.age];} "age-keygen -o $out";
  secretsFile = pkgs.runCommand "vm-alerts.yaml" {nativeBuildInputs = [pkgs.age pkgs.sops];} ''
    printf 'pushover-token: token-from-file\npushover-user: user-from-file\n' >plain.yaml
    sops encrypt --age "$(age-keygen -y ${ageKey})" plain.yaml >$out
  '';

  # TLS for the client's headscale and its DERP, as Traefik serves them
  tls = pkgs.runCommand "tls" {nativeBuildInputs = [pkgs.openssl];} ''
    mkdir $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -days 365 -nodes \
      -out $out/cert.pem -keyout $out/key.pem -subj /CN=client -addext subjectAltName=DNS:client
  '';

  fakePushover = pkgs.writeText "fake-pushover.py" ''
    import http.server
    import re

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            fields = dict(re.findall(rb'name="(\w+)"\r\n\r\n(.*?)\r\n', body, re.S))
            with open("/tmp/pushover.log", "ab") as log:
                log.write(b" | ".join(fields.get(k, b"") for k in (b"token", b"user", b"title")) + b"\n")
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'{"status":1}')

    http.server.HTTPServer(("", 8000), Handler).serve_forever()
  '';
in {
  den.hosts.x86_64-linux.vm-alerts = lib.mkMerge [
    (vmTest {
      nodes.client = {
        networking.firewall = {
          allowedTCPPorts = [443 8000 8001 8443];
          allowedUDPPorts = [3478];
        };
        security.pki.certificateFiles = ["${tls}/cert.pem"];
        services.tailscale.enable = true;
        # The tailnet's coordinator, with its own DERP and STUN: no internet here
        services.headscale = {
          enable = true;
          settings = {
            server_url = "https://client:8443";
            dns = {
              base_domain = "tail.test";
              override_local_dns = false;
            };
            derp = {
              urls = [];
              server = {
                enabled = true;
                region_id = 999;
                stun_listen_addr = "0.0.0.0:3478";
              };
            };
          };
        };
        # 443 is the certificate test's until headscale needs it: nginx
        # takes 8443, and the tailnet reaches it there
        services.nginx = {
          enable = true;
          virtualHosts.client = {
            onlySSL = true;
            listen = [
              {
                addr = "0.0.0.0";
                port = 8443;
                ssl = true;
              }
            ];
            sslCertificate = "${tls}/cert.pem";
            sslCertificateKey = "${tls}/key.pem";
            locations."/" = {
              proxyPass = "http://127.0.0.1:8080";
              proxyWebsockets = true;
            };
          };
        };
        systemd.services = {
          pushover = {
            wantedBy = ["multi-user.target"];
            script = "exec ${pkgs.python3}/bin/python3 ${fakePushover}";
          };
          peer = {
            wantedBy = ["multi-user.target"];
            script = "exec ${pkgs.python3}/bin/python3 -m http.server 8001 --directory /etc";
          };
          # Started by the test: TLS with a certificate that has 30 days left
          tls.script = ''
            ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj /CN=client -keyout /tmp/key.pem -out /tmp/cert.pem
            exec ${pkgs.openssl}/bin/openssl s_server -quiet -accept 443 -cert /tmp/cert.pem -key /tmp/key.pem -www
          '';
        };
      };
      extraModules = [
        inputs.sops-nix.nixosModules.sops
        ({nodes, ...}: {
          security.pki.certificateFiles = ["${tls}/cert.pem"];
          services.tailscale.enable = true;
          systemd.globalEnvironment.PUSHOVER_API = "http://${nodes.client.networking.primaryIPAddress}:8000/";

          # What the alerts aspect declares from a host's secrets file
          sops = {
            defaultSopsFile = secretsFile;
            secrets = {
              pushover-token = {};
              pushover-user = {};
            };
            # sops-nix won't take a key from the store, which every user can
            # read: a copy in /run, made before it decrypts, does for a test
            age.keyFile = "/run/age/key.txt";
            # The file is built, so checking it at evaluation would build it
            # there, an x86_64 build even on the Mac. sops-nix still decrypts
            # it at boot, which is what the test is after.
            validateSopsFiles = false;
          };
          system.activationScripts = {
            age-key = lib.stringAfter ["specialfs"] "install -D -m 400 ${ageKey} /run/age/key.txt";
            setupSecrets.deps = ["age-key"];
          };
        })
      ];

      testScript = {nodes, ...}: ''
        import datetime as dt
        import json

        def pushed():
            return client.succeed("cat /tmp/pushover.log 2>/dev/null || true")

        start_all()
        client.wait_for_open_port(8000)
        client.wait_for_open_port(8001)
        machine.wait_for_unit("multi-user.target")
        # The tests start the checks themselves
        machine.succeed("systemctl stop alert-disk.timer alert-peer.timer alert-certs.timer")

        with subtest("both join the client's tailnet, and only DERP links them"):
            # Direct UDP from the client is dropped (STUN aside), so no direct
            # path forms and every ping goes through DERP. In raw: tailscaled
            # puts its own accept for its port at the top of INPUT
            for ipt, addr in [("iptables", "${nodes.client.networking.primaryIPAddress}"), ("ip6tables", "${nodes.client.networking.primaryIPv6Address}")]:
                machine.succeed(f"{ipt} -w -t raw -I PREROUTING -p udp -s {addr} ! --sport 3478 -j DROP")
            client.wait_for_unit("headscale.service")
            client.wait_for_open_port(8443)
            client.succeed("headscale users create test")
            key = json.loads(client.succeed("headscale preauthkeys create --user 1 --reusable -o json"))["key"]
            for node in [client, machine]:
                node.wait_for_unit("tailscaled.service")
                node.succeed(f"tailscale up --login-server https://client:8443 --auth-key {key} --accept-dns=false")
            machine.wait_until_succeeds("tailscale ping --until-direct=false -c 1 client", timeout=dt.timedelta(seconds=60))
            # tailscale ping's default fails without a direct path, however
            # many pings DERP answers: the check must not use it
            machine.fail("tailscale ping -c 3 --timeout 10s client")

        with subtest("a full disk alerts once, then once more when it's fine"):
            machine.succeed("fallocate -l $(( $(df --output=avail -B1 / | tail -1) - $(df --output=size -B1 / | tail -1) / 20 )) /fill")
            machine.succeed("systemctl start alert-disk")
            machine.succeed("systemctl start alert-disk")
            assert pushed().count("% full") == 1, pushed()
            assert "token-from-file" in pushed() and "user-from-file" in pushed(), pushed()
            machine.succeed("rm /fill")
            machine.succeed("systemctl start alert-disk")
            assert pushed().count("is back to") == 1, pushed()

        with subtest("the peer is down after two failed checks, once, and then back up"):
            machine.succeed("systemctl start alert-peer")
            client.succeed("systemctl stop peer")
            machine.succeed("systemctl start alert-peer")
            assert "is down" not in pushed(), pushed()
            machine.succeed("systemctl start alert-peer")
            machine.succeed("systemctl start alert-peer")
            assert pushed().count("is down") == 1, pushed()
            client.succeed("systemctl start peer")
            client.wait_for_open_port(8001)
            machine.succeed("systemctl start alert-peer")
            assert pushed().count("is back up") == 1, pushed()

        with subtest("a peer that answers only through DERP is up"):
            assert "via DERP" in machine.succeed("tailscale ping --until-direct=false -c 1 client")
            machine.succeed("systemctl start alert-peer")
            machine.succeed("systemctl start alert-peer")
            machine.fail("test -e /run/alerts/peer-fails")
            assert pushed().count("is down") == 1, pushed()

        with subtest("a certificate that can't be checked alerts once, then once more when it's fine"):
            machine.succeed("systemctl start alert-certs")
            machine.succeed("systemctl start alert-certs")
            assert pushed().count("Certificate for client\n") == 1, pushed()
            client.succeed("systemctl start tls")
            client.wait_for_open_port(443)
            machine.succeed("systemctl start alert-certs")
            assert pushed().count("Certificate for client is fine again") == 1, pushed()
      '';
    })
    {
      settings.alerts = {
        peer = "client";
        peerUrl = "http://client:8001/";
        certHosts = ["client"];
      };
    }
  ];

  den.aspects.vm-alerts.includes = [den.aspects.alerts];
}
