{
  den,
  lib,
  ...
}: let
  # headscale's MagicDNS domain, as hosts.nix sets it for semaphore, which
  # runs headscale. Should headscale move, this fails to evaluate rather than
  # go stale.
  tailnetDomain = den.hosts.x86_64-linux.semaphore.settings.headscale.baseDomain;

  # Fleet hosts that publish a host key, from the ssh-roster pipe: the same
  # set for NixOS (services.openssh) and nix-darwin (programs.ssh), so hexley
  # trusts the fleet's host keys too.
  knownHosts = ssh-keys:
    lib.listToAttrs (map (e:
      lib.nameValuePair e.source.host.name {
        publicKey = e.value.host;
        # The MagicDNS name, for ssh over the tailnet. No 100.64.x
        # addresses: headscale hands those out, and the repo doesn't know
        # them.
        extraHostNames = [
          "${e.source.host.name}.local"
          "${e.source.host.name}.${tailnetDomain}"
        ];
      }) (lib.filter (e: e.value.host != null) ssh-keys))
    // {
      # Avoid a TOFU prompt on the first SSH-based git clone from a fresh host.
      "github.com".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    };

  # Deploys (just deploy, from vermilion) never go over the tailnet: a change
  # to Tailscale or headscale could cut it mid-deploy. semaphore by its
  # public IPv4 (its apex A record), parallax by its static LAN address
  # (hosts/parallax.nix). HostKeyAlias keeps the roster's host keys. NixOS
  # only: hexley can be away from home, and doesn't deploy.
  deployRoutes = ''
    Host semaphore
      HostName 178.104.35.171
      HostKeyAlias semaphore
    Host parallax
      HostName 10.0.10.10
      HostKeyAlias parallax
  '';

  # Every key the fleet publishes for one user, whichever host it's on.
  userKeys = name: ssh-keys:
    lib.concatMap (e: e.value.users.${name} or []) ssh-keys;

  # Keys of devices that aren't den hosts, so no host aspect publishes them:
  # steve's phone. They log in like the roster's keys, at the disk-unlock
  # prompt too (luks-ssh-unlock reads authorizedKeys), but stay out of git's
  # allowed signers: these devices sign no commits. A Secure Enclave key
  # never leaves its phone, so a wipe, a restore or a new phone means a new
  # key: replace it here and deploy every host.
  deviceKeys = {
    steve = [
      # Prompt 3's Secure Enclave key
      "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBGVKVFhOSVtJ4xK89Z3jXBhqNU5MQ03hLXXLJ44egXD5CgolnITdnTO6T9PFWSpHoCtMiuje96gEqSMyw9aePmU= steve@iphone"
    ];
  };
in {
  # Each host aspect publishes its own keys under `ssh-keys`:
  #   ssh-keys.host = "<host public key>";             (optional)
  #   ssh-keys.users.<name> = "<that user's key on this host>";   (or a list)
  # Typed, so a misspelled field stops evaluation instead of leaving a key
  # out of the roster.
  den.attributes.ssh-keys = {
    description = "SSH public keys a host publishes to the fleet";
    type = lib.types.submodule {
      options = {
        host = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
        };
        users = lib.mkOption {
          type = with lib.types; attrsOf (coercedTo str lib.singleton (listOf str));
          default = {};
        };
      };
    };
  };

  # Every host sees every host's keys. collectAll rather than collect:
  # collect only reaches sibling scopes, which leaves out hexley (darwin).
  den.policies.ssh-roster = {host, ...}: [
    (den.lib.policy.pipe.from "ssh-keys" [
      (den.lib.policy.pipe.collectAll ({host, ...}: true))
      den.lib.policy.pipe.withProvenance
    ])
  ];
  den.schema.host.includes = [den.policies.ssh-roster];

  den.aspects.openssh = {user, ...}: {
    nixos = {
      lib,
      ssh-keys,
      ...
    }: {
      services.openssh = {
        enable = true;
        openFirewall = true;
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PermitRootLogin = "no";
          AllowUsers = [user.name];
          MaxAuthTries = 3;
          # invaliduser covers names outside AllowUsers (root, admin, ...), which
          # sshd doesn't count as authfail
          PerSourcePenalties = "crash:3600s authfail:3600s invaliduser:3600s max:86400s";
          # Never lock out our own devices on the tailnet (Tailscale's IPv4 and
          # IPv6 ranges)
          PerSourcePenaltyExemptList = "100.64.0.0/10,fd7a:115c:a1e0::/48";
          X11Forwarding = false;
          # Unbind stale forwarded sockets (e.g. gpg-agent) before rebinding
          StreamLocalBindUnlink = true;
        };

        # Only trust the root-managed authorized_keys.d (populated declaratively
        # below), never ~/.ssh/authorized_keys
        authorizedKeysInHomedir = false;

        knownHosts = knownHosts ssh-keys;
      };

      users.users.${user.name}.openssh.authorizedKeys.keys =
        userKeys user.name ssh-keys ++ deviceKeys.${user.name} or [];

      programs.ssh.extraConfig = deployRoutes;
    };

    # git's allowed signers (gpg.ssh.allowedSignersFile in dotfiles/gitconfig):
    # each machine signs commits with the key it publishes here, so these are
    # the keys git trusts. git uses the principal only to name the key, so it's
    # the user name, not a copy of gitconfig's e-mail.
    homeManager = {
      lib,
      ssh-keys,
      ...
    }: {
      xdg.configFile."git/allowed_signers".text =
        lib.concatMapStrings (key: "${user.name} ${key}\n") (userKeys user.name ssh-keys);
    };

    darwin = {
      pkgs,
      ssh-keys,
      ...
    }: {
      environment.systemPackages = with pkgs; [
        openssh
      ];
      programs.ssh.knownHosts = knownHosts ssh-keys;
    };

    # Only the host keys: NixOS rewrites the rest of /etc/ssh on every boot,
    # and a persisted copy would hide it.
    persist = {
      files = [
        "/etc/ssh/ssh_host_ed25519_key"
        "/etc/ssh/ssh_host_ed25519_key.pub"
        "/etc/ssh/ssh_host_rsa_key"
        "/etc/ssh/ssh_host_rsa_key.pub"
      ];
    };
  };
}
