# Alerts VM test (server/alerts.nix): the client plays Pushover's API and
# a watched peer. It asserts that a disk over 85 % sends one alert, not one
# per run, and one more when it's fine again; that a peer is reported down
# only after two failed checks, once, and back up when it answers again;
# that a certificate that can't be checked alerts once, and once more when
# it's fine; and that the credentials come from the secrets files. SMART
# needs real disks, so it isn't run here.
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

  # Answers like Pushover and logs one line per message: token | user | title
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
        networking.firewall.allowedTCPPorts = [443 8000 8001];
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
        ({nodes, ...}: {
          systemd.globalEnvironment.PUSHOVER_API = "http://${nodes.client.networking.primaryIPAddress}:8000/";
        })
      ];

      testScript = ''
        def pushed():
            return client.succeed("cat /tmp/pushover.log 2>/dev/null || true")

        start_all()
        client.wait_for_open_port(8000)
        client.wait_for_open_port(8001)
        machine.wait_for_unit("multi-user.target")
        # The tests start the checks themselves
        machine.succeed("systemctl stop alert-disk.timer alert-peer.timer alert-certs.timer")
        machine.succeed("install -d -m 700 /run/secrets")
        machine.succeed("printf token-from-file > /run/secrets/pushover-token")
        machine.succeed("printf user-from-file > /run/secrets/pushover-user")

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
        peerUrl = "http://client:8001/";
        certHosts = ["client"];
      };
    }
  ];

  den.aspects.vm-alerts.includes = [den.aspects.alerts];
}
