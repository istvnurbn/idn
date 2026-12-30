{den, ...}: {
  den.aspects.claude = {
    # The desktop app; Claude Code and its tools are NixOS-only
    darwin.homebrew.casks = ["claude"];

    nixos = {
      host,
      lib,
      pkgs,
      ...
    }: {
      # shortcut: fastmcp 3.4.7, which mcp-nixos is built on, fails one test
      # against mcp 1.30: the test compares a stored OAuth client field by
      # field, and mcp added an `issuer`. fastmcp itself works. nixpkgs skips the
      # same test from fastmcp 3.4.18 on (NixOS/nixpkgs#609134); the warning
      # says when that version has arrived and this overlay can go.
      nixpkgs.overlays = [
        (_: prev: {
          pythonPackagesExtensions =
            prev.pythonPackagesExtensions
            ++ [
              (_: pyPrev: {
                fastmcp =
                  lib.warnIf (pyPrev.fastmcp.version != "3.4.7")
                  "fastmcp is past 3.4.7: delete its overlay in modules/tools/claude.nix"
                  (pyPrev.fastmcp.overridePythonAttrs (old: {
                    disabledTests = old.disabledTests ++ ["test_storage_data_structure"];
                  }));
              })
            ];
        })
      ];

      environment.systemPackages = with pkgs; [
        claude-code
        nodejs # plugin hooks run node, ponytail's among them
        mcp-nixos # started by the .mcp.json in idn and idn-primer
      ];

      environment.variables = {
        # Claude writes its commands for bash. Under zsh, the login shell, they
        # trip on zsh's glob rules and on ~/.zshrc's aliases and zoxide cd.
        CLAUDE_CODE_SHELL = lib.getExe pkgs.bashInteractive;

        # Claude Code keeps its main config in ~/.claude.json, outside ~/.claude,
        # and replaces it by rename, which a persisted single file does not
        # survive. On impermanent hosts, point it into the persisted directory.
        CLAUDE_CONFIG_DIR = lib.mkIf (host.hasAspect den.aspects.impermanence) "$HOME/.claude";
      };
    };

    persistHome = {
      directories = [
        ".claude"
      ];
    };
  };
}
