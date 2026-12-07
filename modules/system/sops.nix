# Secrets with sops-nix. Encrypted files live in secrets/, their recipients in
# the repo root's .sops.yaml. Each host decrypts with its own SSH host key,
# used as it is (no ssh-to-age), at activation.
{
  den,
  inputs,
  ...
}: let
  persistPath = import ./_persist-path.nix {inherit den;};
in {
  flake-file.inputs.sops-nix = {
    url = "github:Mic92/sops-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  den.aspects.sops = {
    nixos = {
      host,
      lib,
      ...
    }: let
      hostSecrets = import ./_host-secrets.nix host;
    in {
      imports = [inputs.sops-nix.nixosModules.sops];

      sops = {
        # A host's own secrets come from secrets/<host>.yaml, once it exists
        defaultSopsFile = lib.mkIf hostSecrets.exists hostSecrets.file;
        # Impermanent hosts read the key from /persist: password secrets are
        # decrypted before impermanence binds it into /etc/ssh.
        age.sshKeyFile = persistPath host "/etc/ssh/ssh_host_ed25519_key";
        age.sshKeyPaths = [];
        gnupg.sshKeyPaths = [];
      };
    };

    # Every user's password hash comes from secrets/shared.yaml, under
    # <name>-password, decrypted before the users are created.
    includes = [
      # Decrypts with the SSH host key that openssh generates and persists
      den.aspects.openssh

      # Atuin's key for the synced shell history (steve/atuin-key.nix)
      den.aspects.atuin-key

      ({user, ...}: {
        nixos = {config, ...}: {
          sops.secrets."${user.userName}-password" = {
            sopsFile = ../../secrets/shared.yaml;
            neededForUsers = true;
          };
          users.users.${user.userName}.hashedPasswordFile =
            config.sops.secrets."${user.userName}-password".path;
        };
      })
    ];
  };
}
