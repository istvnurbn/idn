# Atuin's encryption key from sops, so a new NixOS host reads the synced
# history after one `atuin login` instead of a key pasted by hand. The `sops`
# aspect includes it. hexley (no sops-nix) and loophole (not a
# recipient of shared.yaml) keep the key in ~/.local/share/atuin/key.
#
# Atuin reads ATUIN_KEY_PATH, so the key stays at sops' own path: a symlink in
# ~/.local/share/atuin would be hidden by impermanence's bind mount there.
# The value is ~/.local/share/atuin/key's content, without a trailing newline.
{
  den.aspects.atuin-key.includes = [
    # Like sops' <user>-password; one atuin account, so the user owns the key
    ({user, ...}: {
      nixos = {config, ...}: {
        sops.secrets.atuin-key = {
          sopsFile = ../../secrets/shared.yaml;
          owner = user.userName;
        };
        environment.sessionVariables.ATUIN_KEY_PATH = config.sops.secrets.atuin-key.path;
      };
    })
  ];
}
