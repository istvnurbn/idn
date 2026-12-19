# Turns a Den host into a check-only VM test. Den resolves the host's
# aspects as usual, but runNixOSTest boots them as the node `machine`
# instead of nixosSystem building them, and the test lands in
# checks.<system>.<host name>. Used by modules/checks/*.nix; the leading
# underscore keeps import-tree from loading it as a module.
{
  inputs,
  lib,
}: {
  testScript,
  users ? {},
  nodes ? {},
  extraModules ? [],
}: {config, ...}: {
  inherit users;
  intoAttr = ["checks" config.system config.name];

  instantiate = {modules, ...}:
    inputs.nixpkgs.legacyPackages.${config.system}.testers.runNixOSTest {
      inherit (config) name;
      inherit testScript;
      # The aspects set nixpkgs.* options
      node.pkgsReadOnly = false;

      nodes =
        nodes
        // {
          machine = {config, ...}: {
            imports = modules ++ extraModules;
            # The nix aspect puts the repo itself in the registry, and
            # dendritic.nix the commit, which would re-run every test on
            # every commit
            nix.registry = lib.mkForce {};
            system.configurationRevision = lib.mkForce null;

            # The docker aspect's btrfs storage driver needs a btrfs
            # /var/lib/docker, and the VM's own disk is ext4: Docker gets a
            # disk of its own, formatted at first boot, so the tests run the
            # driver the hosts run
            virtualisation = lib.mkIf config.virtualisation.docker.enable {
              emptyDiskImages = [
                {
                  size = 4096;
                  driveConfig.deviceExtraOpts.serial = "docker";
                }
              ];
              fileSystems."/var/lib/docker" = {
                device = "/dev/disk/by-id/virtio-docker";
                fsType = "btrfs";
                autoFormat = true;
              };
            };
          };
        };
    };
}
