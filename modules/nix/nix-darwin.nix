{
  # master, on nixpkgs-unstable: hexley, the only Mac, runs unstable
  # (hosts.nix). nix-darwin's release branches refuse any other nixpkgs release.
  flake-file.inputs.darwin = {
    url = "github:nix-darwin/nix-darwin";
    inputs.nixpkgs.follows = "nixpkgs-unstable";
  };

  # darwin-rebuild and the other darwin-* tools come with nix-darwin
  # (system.tools). The Mac keeps nixpkgs' platform check, like every host:
  # abcde, the one Linux-only package it runs, is allowed in media-cli.nix.
  den.aspects.nix-darwin = {};
}
