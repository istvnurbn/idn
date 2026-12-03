# Docker hardening VM test (services/docker.nix), with a probe web server
# image built here, so nothing is downloaded. It asserts that
#   - a port published without an address only listens on loopback,
#   - with denyForwarded, a port published on every address is still
#     unreachable from another machine, and is reachable once DOCKER-USER
#     is flushed (so the rules are what closes it), and a firewall reload
#     puts them back,
#   - containers still reach the outside,
#   - the host reaches a container on an internal network (reverse proxies
#     on the host network rely on it) while that container reaches nothing.
#
#   nix build .#checks.x86_64-linux.vm-docker -L
{
  den,
  inputs,
  lib,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  vmTest = import ./_vm-test.nix {inherit inputs lib;};

  probe = pkgs.dockerTools.buildImage {
    name = "probe";
    tag = "latest";
    copyToRoot = [pkgs.busybox (pkgs.writeTextDir "www/index.html" "probe")];
    config.Cmd = ["httpd" "-f" "-p" "8080" "-h" "/www"];
  };
  curl = "${pkgs.curl}/bin/curl --silent --fail --max-time 5";
in {
  den.hosts.x86_64-linux.vm-docker = lib.mkMerge [
    (vmTest {
      nodes.client = {
        networking.firewall.allowedTCPPorts = [8000];
        systemd.services.web = {
          wantedBy = ["multi-user.target"];
          script = ''
            mkdir -p /srv/www && echo client >/srv/www/index.html
            exec ${pkgs.busybox}/bin/httpd -f -p 8000 -h /srv/www
          '';
        };
      };
      # The aspect's btrfs storage driver needs a btrfs /var/lib/docker; the
      # VM's disk is ext4
      extraModules = [{virtualisation.docker.storageDriver = lib.mkForce "overlay2";}];

      testScript = {nodes, ...}: let
        host = nodes.machine.networking.hostName;
        client = nodes.client.networking.primaryIPAddress;
      in ''
        run = "docker run -d --pull never"

        start_all()
        machine.wait_for_unit("docker.service")
        machine.succeed("docker load < ${probe}")
        client.wait_for_open_port(8000)

        with subtest("a port published without an address is loopback-only"):
            machine.succeed(f"{run} --name loop -p 8081:8080 probe:latest")
            machine.wait_until_succeeds("${curl} http://127.0.0.1:8081")
            assert "127.0.0.1:8081" in machine.succeed("docker port loop 8080")
            client.fail("${curl} http://${host}:8081")

        with subtest("DOCKER-USER drops a port published on every address"):
            machine.succeed(f"{run} --name open -p 0.0.0.0:8082:8080 probe:latest")
            machine.wait_until_succeeds("${curl} http://127.0.0.1:8082")
            client.fail("${curl} http://${host}:8082")
            # Without the rules, Docker's NAT lets it through...
            machine.succeed("iptables -w -F DOCKER-USER")
            client.wait_until_succeeds("${curl} http://${host}:8082", timeout=30)
            # ...and a firewall reload puts them back
            machine.succeed("systemctl reload firewall")
            client.wait_until_fails("${curl} http://${host}:8082", timeout=30)

        with subtest("containers still reach the outside"):
            machine.succeed("docker run --rm --pull never probe:latest wget -qO- http://${client}:8000/ | grep client")

        with subtest("the host reaches a container on an internal network, which reaches nothing"):
            machine.succeed("docker network create --internal sealed")
            machine.succeed(f"{run} --name sealed --network sealed probe:latest")
            ip = machine.succeed("docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' sealed").strip()
            machine.wait_until_succeeds(f"${curl} http://{ip}:8080")
            machine.fail("docker exec sealed wget -qO- -T 3 http://${client}:8000/")
      '';
    })
    {settings.docker.denyForwarded = true;}
  ];

  den.aspects.vm-docker.includes = [den.aspects.docker];
}
