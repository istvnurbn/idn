{lib, ...}: {
  den.aspects.tailscale = {
    # Hosts join the self-hosted headscale on semaphore (services/headscale.nix)
    # once, by hand: `sudo tailscale up --login-server https://headscale.ittaspajtatanc.hu`,
    # then `sudo systemctl restart tailscaled-set`, since `up` resets the
    # flags set below. tailscaled keeps the login in /var/lib/tailscale,
    # persisted below.

    # An exit node routes the tailnet's internet traffic. Advertising is set
    # here per host (hosts.nix); approving it and deciding who may use it is
    # headscale's policy, edited in Headplane without a rebuild.
    settings.exitNode = lib.mkEnableOption "advertising this host as a Tailscale exit node";

    nixos = {
      config,
      host,
      lib,
      ...
    }: let
      exitNode = host.settings.tailscale.exitNode;
    in {
      # Enable Tailscale
      services.tailscale = {
        enable = true;

        # Do not bypass the firewall for all incoming traffic
        extraSetFlags = ["--netfilter-mode=nodivert"] ++ lib.optional exitNode "--advertise-exit-node";

        # Disabling logging and telemetry
        extraDaemonFlags = ["--no-logs-no-support"];

        # IP forwarding, which an exit node needs
        useRoutingFeatures = lib.mkIf exitNode "server";
      };

      # With nodivert, tailscaled adds no NAT or FORWARD rules of its own, so
      # the exit node's traffic is masqueraded here. The NAT module also
      # accepts it in FORWARD, after Docker's chains and before any DROP
      # policy Docker sets there.
      networking.nat = lib.mkIf exitNode {
        enable = true;
        internalInterfaces = ["tailscale0"];
        enableIPv6 = true;
      };

      # tailscaled adds connmark rules once it's up; where module loading gets
      # locked after boot (server-internet-facing), load the module first
      boot.kernelModules = lib.mkIf config.security.lockKernelModules ["xt_connmark"];

      # Firewall settings for Tailscale
      networking = {
        firewall = {
          allowedUDPPorts = [41641];
          trustedInterfaces = ["tailscale0"];
        };
      };
    };

    darwin = {
      homebrew.casks = [
        "tailscale-app"
      ];
    };

    persist = {
      directories = [
        "/var/lib/tailscale"
      ];
    };
  };
}
