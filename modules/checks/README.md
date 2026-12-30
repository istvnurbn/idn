# Checks

`just check` runs `nix flake check .`: every check in this folder, plus formatting and `flake.nix`. Each check's file says at its top what it asserts and how to run it alone. This page is the map: which check proves what, where each one runs, and how to poke at a VM by hand.

## Where they run

`nix flake check` builds only the checks of the machine's own platform:

| Platform         | Run from                                  | Checks                                                                                                                       |
| ---------------- | ----------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `x86_64-linux`   | vermilion, parallax, or any Linux machine | `host-*` for every NixOS host, all the VM and install tests, and the evaluation and script checks                            |
| `aarch64-darwin` | hexley                                    | `host-hexley`, `no-test-keys`, `nyx-kernel`, `picard-ini-filter`, `abcde-names`, `treefmt`, `check-flake-file`; no VM tests |

`no-test-keys` and `nyx-kernel` only evaluate, so hexley's `just check` still covers the Linux hosts for them.

To run one check alone (`-L` prints its log as it runs; on hexley the system is `aarch64-darwin`):

```sh
nix build .#checks.x86_64-linux.<name> -L
```

`vm-boot-chain` can hang when it runs alongside the other VM tests. Alone, it passes, so on Linux `just check` builds it first. `nix flake check` then finds it in the store and doesn't run it again.

## What each proves

### Builds and formatting

- [`host-<name>`](hosts.nix): each host's full system build, so `just check` catches build failures and not only evaluation errors. hexley builds only on hexley.
- `treefmt`: every Nix file is formatted the way alejandra writes it. `nix fmt` fixes it.
- `check-flake-file`: `flake.nix` is what flake-file writes from the inputs the aspects declare. `just write` fixes it.

### VM tests

- [`vm-server` and `vm-internet-facing`](server.nix): the shared server aspects and their hardening, booted next to a client. A tmux session outlives the login that started it, and mosh-server starts over SSH.
- [`vm-docker`](docker.nix): Docker's hardening, on the hosts' btrfs storage driver. A port published without an address stays on loopback, `denyForwarded` keeps other machines off a port published on every address, containers still reach out, and the host reaches containers on internal networks.
- [`vm-alerts`](alerts.nix): the Pushover alerts for disk space, for a watched peer going down and coming back (a peer that answers only through DERP is up), and for a certificate that can't be checked, each sent once per change of state. They go to a stand-in for Pushover's API, with the credentials from a sops file that sops-nix decrypts at boot.
- [`vm-tailnet`](tailnet.nix): semaphore's tailnet. A server and a client register with headscale, the client's internet traffic leaves through the server as exit node past Docker's forward deny, the tailnet's resolver comes from headscale's environment, Headplane and atuin answer, Docker still works after the kernel module lock, and headscale turns OIDC on once the issuer answers, however late it comes up.
- [`vm-samba`](samba.nix): the LAN's shares. Guests write to public and only read media, steve writes to media and torrents, and SMB listens on the LAN interface only. A device routed to the LAN address through a trusted interface (eth3, standing in for tailscale0) reaches it, as tailnet devices do through parallax's route; the same route through an untrusted interface doesn't.
- [`vm-boot-chain`](boot-chain.nix): the encrypted desktop boot on UEFI with Secure Boot and a software TPM. Lanzaboote boots with Secure Boot on, root unlocks at the `hu` console prompt, over initrd SSH and by the TPM, the data disk opens through its keyfile, home-manager comes up, and it hibernates to the swapfile and resumes from the encrypted root.

### Install tests

- [`install-impermanence-root`, `install-impermanence-root-luks` and `install-data`](install.nix): disko formats each disk layout, the host is installed onto it and booted, and the mounts and `/etc/fstab` must match the layout (one `subvol=` per subvolume mount). The impermanence root is also rebooted once: a file on `/` is gone and its old root sits under `old_roots/`, while persisted paths in `/` and in home, `/etc/machine-id` and `/var/log` keep their content. `install-impermanence-root` builds from nixpkgs-unstable like vermilion, the `-luks` one from stable.
- [`install-hardlinks`](hardlinks.nix): on parallax's real data-disk layout, a download is hardlinked into the media folders as the services' own users, and through a bind mount the way a container sees it.

### Evaluation and script checks

- [`no-test-keys`](no-test-keys.nix): no host trusts one of nixpkgs' snakeoil SSH keys or takes an initrd secret or SSH host key from the Nix store.
- [`nyx-kernel`](nyx-kernel.nix): a host's CachyOS kernel is the one Nyx's own flake builds, so it comes from Nyx's cache instead of compiling on the host.
- [`picard-ini-filter`](picard-ini-filter.nix): the git filter for Picard.ini keeps each machine's own lines out of commits and puts them back on checkout, under bash with gawk and under dash with one-true-awk (the Mac's awk).
- [`abcde-names`](abcde-names.nix): abcde names files the way Picard's naming script does.

## Drive a VM by hand

Start a test's interactive driver, then in its Python prompt boot the machines and open a shell on one:

```console
nix run '.#checks.x86_64-linux.<name>.driverInteractive'
>>> start_all()
>>> machine.shell_interact()
```

vermilion also builds as a VM of itself that logs `steve` in on tty1. Its VM-only settings sit under `virtualisation.vmVariant` in [`modules/hosts/vermilion.nix`](../hosts/vermilion.nix), so the real system is unchanged:

```console
nix build '.#nixosConfigurations.vermilion.config.system.build.vm'
./result/bin/run-vermilion-vm   # keeps its disk in ./vermilion.qcow2
```

## Add a check

A check is a file in this folder. Files whose name starts with `_` are helpers that import-tree skips:

- [`_vm-test.nix`](_vm-test.nix) turns a den host into a VM test: declare `den.hosts.x86_64-linux.<name>` with it, and the host's aspects boot as the node `machine`. `nodes` adds more machines and `extraModules` adds test-only settings to `machine`. A machine with Docker gets a btrfs disk of its own at `/var/lib/docker`, so it runs the hosts' storage driver. [`samba.nix`](samba.nix) is a short example.
- [`_install-test.nix`](_install-test.nix) does the same for a disko install test: it checks the booted mounts against the layout's disko declaration, then runs `extraChecks`.
- [`_probe-image.nix`](_probe-image.nix) is a tiny web server image for the Docker tests, built here so nothing is downloaded.
- Anything else sets `flake.checks` for `den.systems` itself, usually a `runCommand` (see [`abcde-names.nix`](abcde-names.nix)).

Keep test keys and other test-only secrets in `extraModules`: `no-test-keys` fails if one reaches a real host.

Then:

1. Describe what the check asserts at the top of its file, with the command that runs it.
2. `git add -N` the file, since the flake only sees files git knows.
3. List it on this page.
