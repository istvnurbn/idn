# A Moonlight kiosk for the TV: the box boots straight into Moonlight on
# tty1, as the `moonlight` user, with no compositor. Moonlight then draws
# on KMS itself (Qt EGLFS + SDL KMSDRM), the path that can put the TV into
# HDR. It comes back by itself when it quits or crashes.
#
# Pairing with the gaming PC and the audio defaults survive reboots.
# Controllers pair over SSH with `bluetoothctl`.
{den, ...}: {
  den.aspects.moonlight-kiosk = {
    includes = with den.aspects; [
      audio
      bluetooth
    ];

    nixos = {
      lib,
      pkgs,
      ...
    }: let
      # Qt's built-in KMS cursor is a 32px image that ignores QT_SCALE_FACTOR.
      # Build a scaled copy of Qt's own cursor atlas (2 -> 64px, 3 -> 96px).
      cursorScale = 2;
      qtCursorFile = name: hash:
        pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/qt/qtbase/v6.11.2/src/plugins/platforms/eglfs/${name}";
          inherit hash;
        };
      eglfsCursor =
        pkgs.runCommand "eglfs-cursor-${toString cursorScale}x" {
          nativeBuildInputs = [pkgs.imagemagick pkgs.jq];
        } ''
          mkdir -p $out
          magick ${qtCursorFile "cursor-atlas.png" "sha256-kmUMu6TnkarX7D6m4/AF7S07awAiZXc9WIG696LZtzw="} \
            -filter point -resize ${toString (cursorScale * 100)}% $out/cursor-atlas.png
          jq --arg img "$out/cursor-atlas.png" --argjson s ${toString cursorScale} \
            '.image = $img | .hotSpots |= map(map(. * $s))' \
            ${qtCursorFile "cursor.json" "sha256-9UQ6g1c/Db6DjJbC7jY04dbrCCQZd4iZIA6gnMFlWVo="} > $out/cursor.json
        '';

      # SDL before 3.4.20 crashes when an audio device vanishes right before
      # SDL's audio is shut down: Moonlight's first stream after boot
      # segfaults. Until nixpkgs has 3.4.20, Moonlight gets that version.
      sdl3Fixed = pkgs.sdl3.overrideAttrs {
        version = "3.4.20";
        src = pkgs.fetchFromGitHub {
          owner = "libsdl-org";
          repo = "SDL";
          tag = "release-3.4.20";
          hash = "sha256-4BzkSQg2LkfMw0+Q66sKncA1vF7td7ulYN8MExWPfls=";
        };
      };
      sdl2Fixed = pkgs.sdl2-compat.override {sdl3 = sdl3Fixed;};
      moonlight =
        if lib.versionOlder pkgs.sdl3.version "3.4.20"
        then
          pkgs.moonlight-qt.override {
            SDL2 = sdl2Fixed;
            SDL2_ttf = pkgs.SDL2_ttf.override {SDL2 = sdl2Fixed;};
          }
        else pkgs.moonlight-qt;
    in {
      # server-base turns fontconfig off; Qt needs it to draw text
      fonts.fontconfig.enable = true;

      # Hardware video decoding on Intel (12th gen and later: the iHD driver)
      hardware.graphics = {
        enable = true;
        extraPackages = [pkgs.intel-media-driver];
      };
      environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

      # Controllers: Steam hardware and uinput for Steam Input, and the
      # udev rules for other gamepads
      hardware = {
        steam-hardware.enable = true;
        uinput.enable = true;
      };
      services.udev.packages = [pkgs.game-devices-udev-rules];

      # Start PipeWire at login instead of on first use, so the audio devices
      # are ready before Moonlight first opens audio (the race behind the
      # crash above)
      systemd.user.services = {
        pipewire.wantedBy = ["default.target"];
        pipewire-pulse.wantedBy = ["default.target"];
      };

      # Dedicated user for the kiosk session
      users.users.moonlight = {
        isNormalUser = true;
        extraGroups = ["audio" "input" "render" "uinput" "video"];
      };

      # Moonlight on tty1, without a compositor. Cage has no HDR support.
      systemd.services.moonlight-kms = {
        description = "Moonlight on KMS";
        after = [
          "systemd-user-sessions.service"
          "systemd-logind.service"
          "getty@tty1.service"
          # Wait for the network to come online before launching Moonlight
          "network-online.target"
          "systemd-resolved.service"
        ];
        wants = ["dbus.socket" "systemd-logind.service" "network-online.target"];
        conflicts = ["getty@tty1.service"];
        wantedBy = ["multi-user.target"];
        # Don't kill a running stream on nixos-rebuild switch
        restartIfChanged = false;
        unitConfig.ConditionPathExists = "/dev/tty1";
        environment = {
          QT_SCALE_FACTOR = "2";
          QT_QPA_EGLFS_CURSOR = "${eglfsCursor}/cursor.json";
          # Use Moonlight's DRM renderer for HDR instead of Vulkan. It follows
          # the host's HDR on/off messages and puts the TV back in SDR when
          # the stream ends. (Mesa's Vulkan path can leave the TV stuck in HDR
          # on teardown.)
          VULKAN_IS_SLOW = "1";
          # Detect controllers that are switched on while Moonlight's menu is
          # open. On SDL3, udev hotplug events are only read when events are
          # pumped, which Moonlight's menu never does; the inotify detection
          # SDL uses instead runs on every controller poll.
          SDL_JOYSTICK_DISABLE_UDEV = "1";
        };
        serviceConfig = {
          ExecStart = "${moonlight}/bin/moonlight";
          User = "moonlight";
          # Full login session on seat0: device access, XDG_RUNTIME_DIR, PipeWire
          PAMName = "login";
          TTYPath = "/dev/tty1";
          TTYReset = "yes";
          TTYVHangup = "yes";
          TTYVTDisallocate = "yes";
          StandardInput = "tty-fail";
          StandardOutput = "journal";
          StandardError = "journal";
          UtmpIdentifier = "tty1";
          UtmpMode = "user";
          # Bring the UI back when Moonlight quits or crashes
          Restart = "always";
          RestartSec = 3;
        };
      };

      # Faster pointer outside the stream. libinput scales motion by
      # 1000 / MOUSE_DPI (1000 when unset), so 500 doubles the speed for
      # every mouse. Lower = faster.
      services.udev.extraHwdb = ''
        mouse:*
         MOUSE_DPI=500
      '';

      # Let mDNS replies in, so Moonlight finds the gaming PC by itself
      networking.firewall.allowedUDPPorts = [5353];

      # vainfo, to check hardware decoding
      environment.systemPackages = [pkgs.libva-utils];

      # Impermanence creates the parents of the folders kept below as root;
      # give them back to moonlight so Qt and WirePlumber can write next to them
      systemd.tmpfiles.rules = map (d: "d /home/moonlight/${d} 0755 moonlight users -") [".config" ".local" ".local/state"];
    };

    # Pairing, settings and audio defaults
    persist.directories = map (directory: {
      inherit directory;
      user = "moonlight";
      group = "users";
      mode = "0700";
    }) ["/home/moonlight/.config/Moonlight Game Streaming Project" "/home/moonlight/.local/state/wireplumber"];
  };
}
