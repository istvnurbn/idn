<div align="center">
  <img src="/assets/nixos-logomark-rainbow-gradient-minimal.png" width="128" alt="NixOS logomark"/>
  <br/>
  <h1>iDN</h1>
  <p>
    <b>istvnurbn's dendritic nixconfig</b>
    <br/>
    <i>A Nix flake to manage my Unices.</i>
  </p>
</div>

## Highlights

- **Dendritic pattern via [den](https://github.com/denful/den):** one aspect per file, with hosts composing aspects directly.
- **Multi-platform:** macOS, NixOS and WSL hosts are all composed from the same shared aspects.
- **Opt-in impermanence:** the btrfs root is wiped on every boot. Every aspect declares what it needs to survive and hosts that don’t opt in simply ignore these entries.
- **Cross-entity user config:** aspects deliver their per-user home manager payload to every user of the host.
- **Convenient to use** — `just` wraps [`nh`](https://github.com/nix-community/nh) with the same subcommands and each host is also exposed as a flake app on its own platform: `nix run .#hostname`

## How it works

Each file in the `modules/` directory describes one _aspect_. Each aspect contains everything it needs on every supported platform, including macOS and NixOS configurations, per-user dotfiles and folders that survive reboots when impermanence is enabled.

A host is simply a list of aspects: if something is on the list, it is on the machine; if it isn't, it isn't. Adding a new machine means creating a new "list".

Flake inputs are declared next to the aspect that uses them, and [flake-file](https://github.com/denful/flake-file) generates `flake.nix` from all of them.

Otherwise, the code is commented generously — partly for you, mostly for the me of six months from now.

## Hosts

| Host        | Platform   | Role                                   |
| ----------- | ---------- | -------------------------------------- |
| `hexley`    | nix-darwin | My everyday MacBookPro18,3             |
| `loophole`  | NixOS-WSL  | Nix tooling and more on my work laptop |
| `parallax`  | NixOS      | Home mini PC: NAS, media, TV kiosk     |
| `semaphore` | NixOS      | Hetzner VPS: headscale, PocketID, web  |
| `vermilion` | NixOS      | AMD gaming desktop                     |

## Usage

```console
just write      # regenerate flake.nix
just update     # update flake inputs
just switch     # build, activate, make boot default
just rollback   # go back a generation
```

Run `just` to see the full list.

## Deploying a server

`just deploy <host>`, on vermilion, deploys semaphore or parallax from a clean checkout of pushed `main`: `nh os test`, then a fresh SSH login, and only if that works `nh os boot`. If the new system breaks SSH, reboot the host: the old system is still the boot default. semaphore is reached over its public address and parallax over the LAN, never the tailnet. Docker Compose changes stay manual (`docker compose up -d` in `/docker`). Afterwards `nixos-version --configuration-revision` on the host names the commit it runs.

Traps:

- A kernel, kernel-parameter, initrd or systemd change applies only after a reboot (`just deploy` says when one is waiting), and semaphore then waits for its SSH LUKS unlock (`ssh -p 2222 root@<its IPv4>`).
- parallax's own kernel or initrd change waits for its TPM, or its unlock on the console or `ssh -p 2222 root@10.0.10.10`.
- A change to Docker's own config restarts every container: Traefik and PocketID on semaphore, Plex and the kiosk on parallax.
- Hetzner's web console is semaphore's last resort. If lockouts keep happening, switch it to deploy-rs, whose magic rollback undoes a deploy that loses SSH.

## Checks

`just check` builds every host of the current platform and, on Linux, boots the VM tests: the server hardening, Docker's firewall, the tailnet, the encrypted boot chain, the disk layouts' installs and more. [`modules/checks/README.md`](modules/checks/README.md) says what each one proves, how to run one alone and how to drive its VMs by hand.

## Secrets

Secrets are encrypted with [sops](https://github.com/getsops/sops) in [`secrets/`](secrets). [`secrets/README.md`](secrets/README.md) covers editing them, adding a machine or a person, and getting back in when no machine can decrypt.

## AI Notice

The idea and the initial design of the work presented here are my own. However, I was assisted by Claude in catching mistakes (numerous and sometimes blatantly obvious) and working through the trickier parts as I'm learning this.

## License

[MIT](LICENSE)
