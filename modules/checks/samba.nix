# Samba VM test (services/samba.nix): who may read and write which share.
# A client on the LAN and an outsider on another network. It asserts that
#   - a guest writes to public, and the file is tango's, group-writable for
#     homelab,
#   - a guest reads media but can't write to it, and can't open torrents,
#   - steve writes to media and torrents, and his files stay homelab's and
#     group-writable (the media apps hardlink and rename them),
#   - SMB only listens and answers on the LAN interface.
#
#   nix build .#checks.x86_64-linux.vm-samba -L
{
  den,
  inputs,
  lib,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  vmTest = import ./_vm-test.nix {inherit inputs lib;};
  name = "vm-samba";
  # The machine answers to its host name
  smb = share: user: cmd: "${pkgs.samba}/bin/smbclient //${name}/${share} -U '${user}' -c '${cmd}'";
in {
  den.hosts.x86_64-linux.${name} = lib.mkMerge [
    (vmTest {
      nodes.client.virtualisation.vlans = [1];
      nodes.outsider.virtualisation.vlans = [2];

      extraModules = [
        ({config, ...}: {
          # eth1 is the LAN, eth2 the other network
          virtualisation.vlans = [1 2];
          # nas-data's folders, without its data disk: the shares' own paths
          systemd.tmpfiles.rules = map (share: "d ${config.services.samba.settings.${share}.path} 2775 root homelab -") ["public" "media" "torrents"];
          users.users.steve = {
            isNormalUser = true;
            extraGroups = ["homelab"];
          };
        })
      ];

      testScript = {nodes, ...}: let
        # Where a share's files land on the machine
        dir = share: nodes.machine.services.samba.settings.${share}.path;
        other4 = (lib.head nodes.machine.networking.interfaces.eth2.ipv4.addresses).address;
        other6 = (lib.head nodes.machine.networking.interfaces.eth2.ipv6.addresses).address;
      in ''
        start_all()
        machine.wait_for_unit("samba-smbd.service")
        machine.wait_for_open_port(445)
        machine.succeed("printf 'pw\\npw\\n' | smbpasswd -s -a steve")
        client.succeed("echo hello > /tmp/f")

        def owner(path):
            return machine.succeed(f"stat -c '%U:%G %a' {path}").strip()

        with subtest("a guest writes to public, as tango"):
            client.succeed("${smb "public" "guest%" "put /tmp/f guest.txt"}")
            assert owner("${dir "public"}/guest.txt") == "tango:homelab 664", owner("${dir "public"}/guest.txt")

        with subtest("a guest reads media but can't write to it, and can't open torrents"):
            machine.succeed("echo film > ${dir "media"}/film.txt")
            client.succeed("${smb "media" "guest%" "get film.txt /tmp/film"}")
            client.succeed("grep -q film /tmp/film")
            client.execute("${smb "media" "guest%" "put /tmp/f guest.txt"}")
            machine.fail("test -e ${dir "media"}/guest.txt")
            client.fail("${smb "torrents" "guest%" "ls"}")

        with subtest("steve writes to media and torrents; his files stay homelab's"):
            for share, path in [("media", "${dir "media"}"), ("torrents", "${dir "torrents"}")]:
                client.succeed(f"${pkgs.samba}/bin/smbclient //${name}/{share} -U 'steve%pw' -c 'put /tmp/f steve.txt'")
                assert owner(f"{path}/steve.txt") == "steve:homelab 664", owner(f"{path}/steve.txt")

        with subtest("SMB is on the LAN interface only"):
            # The local address column: never the other network or every address
            local = [line.split()[3] for line in machine.succeed("ss -Hltn 'sport = :445'").splitlines()]
            for addr in local:
                assert not addr.startswith(("${other4}:", "[${other6}]:", "0.0.0.0:", "[::]:", "*:")), local
            outsider.fail("${pkgs.netcat}/bin/nc -z -w 3 ${other4} 445")
      '';
    })
    {settings.samba.interface = "eth1";}
  ];

  den.aspects.${name}.includes = [den.aspects.samba];
}
