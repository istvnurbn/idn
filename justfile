_default:
    @just --list --unsorted

# Generate a new flake.nix file
write:
    nix run .#write-flake

# Update flake inputs to their latest revisions
update *args:
    nix flake update --commit-lock-file --flake . {{ args }}

# vm-boot-chain can hang next to the other VM tests, so build it first, alone.
# The full check then finds it in the store and doesn't run it again
# Run nix flake check: this platform's hosts, formatting and the VM tests
[linux]
check:
    nix build --no-link .#checks.x86_64-linux.vm-boot-chain
    nix flake check .

# Run nix flake check: this platform's hosts and formatting
[macos]
check:
    nix flake check .

# Move the stable inputs to another release, e.g. `just bump-stable 26.11`
bump-stable version:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "{{ version }}" =~ ^[0-9]{2}\.(05|11)$ ]] || { echo "bump-stable: '{{ version }}' is not a release like 26.11" >&2; exit 1; }
    # Same branch names as the urls in modules/flake-inputs.nix and nix/wsl.nix
    for ref in NixOS/nixpkgs:nixos nix-community/home-manager:release nix-community/NixOS-WSL:release; do
        repo=${ref%%:*} branch=${ref#*:}-{{ version }}
        git ls-remote --exit-code --heads "https://github.com/$repo" "$branch" >/dev/null \
            || { echo "bump-stable: $repo has no $branch branch yet; try again once {{ version }} is out" >&2; exit 1; }
    done
    sed -i 's/^  config\.idn\.stableRelease = ".*";$/  config.idn.stableRelease = "{{ version }}";/' modules/flake-inputs.nix
    grep -q '^  config\.idn\.stableRelease = "{{ version }}";$' modules/flake-inputs.nix \
        || { echo "bump-stable: idn.stableRelease line not found in modules/flake-inputs.nix" >&2; exit 1; }
    just write
    nix flake update --flake . nixpkgs home-manager nixos-wsl

# Linux only: hexley can't build x86_64-linux, and vermilion isn't always on
# Deploy a server from pushed main: activate, check a fresh SSH login, then make it the boot default
[linux]
deploy host:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ -z $(git status --porcelain) ]] || { echo "deploy: commit first" >&2; exit 1; }
    git fetch -q origin main
    [[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || { echo "deploy: push first" >&2; exit 1; }
    # sudo asks no password on NixOS; without this nh wants a TTY for it
    flags=(. -H {{ host }} --target-host {{ host }} --elevation-strategy passwordless)
    nh os test "${flags[@]}"
    # Only once a new login works does the new system become the boot
    # default; until then a reboot brings back the old one
    ssh -o ConnectTimeout=10 {{ host }} true \
        || { echo "deploy: fresh SSH failed. Reboot {{ host }} to get the old system back" >&2; exit 1; }
    nh os boot "${flags[@]}"
    ssh {{ host }} nixos-version --configuration-revision
    # A switch can't swap the running kernel (or its parameters), the initrd
    # or systemd itself: name what waits for a reboot
    pending=$(ssh {{ host }} 'new=/nix/var/nix/profiles/system old=/run/booted-system
        for f in kernel initrd systemd; do [ "$(readlink $old/$f)" = "$(readlink $new/$f)" ] || echo $f; done
        cmp -s $old/kernel-params $new/kernel-params || echo kernel-params')
    [[ -z $pending ]] || echo "deploy: reboot {{ host }} to run the new" $pending >&2

# Perform a manual clean (garbage collect and wipe-history)
clean *args:
    nh clean all {{ args }}

# Build the new configuration
[linux]
build *args:
    nh os build {{ args }}

# Build and activate the new configuration
[linux]
test *args:
    nh os test {{ args }}

# Build the new configuration and make it the boot default
[linux]
boot *args:
    nh os boot {{ args }}

# Build and activate the new configuration, and make it the boot default
[linux]
switch *args:
    nh os switch {{ args }}

# List available generations from profile path
[linux]
info *args:
    nh os info {{ args }}

# Rollback to a previous generation
[linux]
rollback *args:
    nh os rollback {{ args }}

# Load system in a repl
[linux]
repl *args:
    nh os repl {{ args }}

# Build the new configuration
[macos]
build *args:
    nh darwin build {{ args }}

# Build and activate the new configuration
[macos]
switch *args:
    nh darwin switch {{ args }}

# List available generations from profile path
[macos]
info *args:
    sudo darwin-rebuild --list-generations {{ args }}

# Rollback to a previous generation
[macos]
rollback *args:
    sudo darwin-rebuild --rollback {{ args }}

# Load system in a repl
[macos]
repl *args:
    nh darwin repl {{ args }}
