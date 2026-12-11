# Fails when a host's CachyOS kernel isn't one that Nyx's own flake builds.
# nix/chaotic.nix applies Nyx's overlay to iDN's pkgs rather than importing
# nixpkgs a second time as Nyx's nyx-overlay module does. If the two drift
# apart after an update, the host compiles its kernel instead of fetching it
# from Nyx's cache. Evaluation only, so hexley's `just check` catches it too.
#
#   nix build .#checks.x86_64-linux.nyx-kernel
{
  config,
  den,
  inputs,
  lib,
  ...
}: let
  # tryEval: one Nyx variant marked broken must not fail every check
  nyxKernels = system:
    lib.concatMap (p: let
      r = builtins.tryEval p.kernel.outPath;
    in
      lib.optional r.success r.value)
    (lib.attrValues (lib.filterAttrs (name: _: lib.hasPrefix "linuxPackages_cachyos" name)
        (inputs.chaotic.legacyPackages.${system} or {})));

  # cachyConfig is the passthru Nyx's CachyOS kernels carry
  drifted = lib.attrNames (lib.filterAttrs (_: host: let
    kernel = host.config.boot.kernelPackages.kernel;
  in
    kernel ? cachyConfig && !lib.elem kernel.outPath (nyxKernels host.pkgs.stdenv.hostPlatform.system))
  (config.flake.nixosConfigurations or {}));
in {
  flake.checks = lib.genAttrs den.systems (system: {
    nyx-kernel = inputs.nixpkgs.legacyPackages.${system}.runCommand "nyx-kernel" {} (
      if drifted == []
      then "touch $out"
      else ''
        echo "CachyOS kernel isn't the one Nyx builds, so it would build locally: ${toString drifted}" >&2
        echo "compare Nyx's overlays/cache-friendly.nix with the overlay in nix/chaotic.nix" >&2
        exit 1
      ''
    );
  });
}
