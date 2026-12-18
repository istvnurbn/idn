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
      # mDNS, so Moonlight finds the gaming PC by itself
      avahi
      bluetooth
    ];

    nixos = {pkgs, ...}: let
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
    in {
      # server-base turns fontconfig off; Qt needs it to draw text
      fonts.fontconfig.enable = true;

      # Hardware video decoding on Intel (12th gen and later: the iHD driver)
      hardware.graphics = {
        enable = true;
        extraPackages = [pkgs.intel-media-driver];
      };
      environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

      # Controllers: these rules give the seat's user the gamepads' hidraw
      # nodes (Valve's too, so no steam-hardware), which SDL reads. Moonlight
      # only reads controllers and creates none, so it needs no uinput.
      services.udev.packages = [pkgs.game-devices-udev-rules];

      # Start PipeWire at login instead of on first use, so the audio devices
      # are ready before Moonlight first opens audio. Without it the first
      # stream after boot has no audio ("Could not connect PulseAudio stream"
      # on SDL 3.4.20; older SDL crashed Moonlight instead).
      systemd.user.services = {
        pipewire.wantedBy = ["default.target"];
        pipewire-pulse.wantedBy = ["default.target"];
      };

      users.users.moonlight = {
        isNormalUser = true;
        extraGroups = ["audio" "input" "render" "video"];
      };

      # No getty on tty1, rather than a Conflicts= on it: getty.target wants
      # autovt@tty1, so a switch can start it again, which would stop Moonlight.
      systemd.services."autovt@tty1".enable = false;

      # Moonlight on tty1, without a compositor. Cage has no HDR support.
      systemd.services.moonlight-kms = {
        description = "Moonlight on KMS";
        after = [
          "systemd-user-sessions.service"
          "systemd-logind.service"
          "network-online.target"
          "systemd-resolved.service"
        ];
        wants = ["dbus.socket" "systemd-logind.service" "network-online.target"];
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
          ExecStart = "${pkgs.moonlight-qt}/bin/moonlight";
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

      # vainfo, to check hardware decoding
      environment.systemPackages = [pkgs.libva-utils];

      # Impermanence creates the home and the parents of the folders kept below
      # as root; give them back to moonlight so Qt, WirePlumber and Moonlight's
      # box art cache (~/.cache) can write there
      systemd.tmpfiles.rules = map (d: "d /home/moonlight/${d} 0755 moonlight users -") ["" ".config" ".local" ".local/state"];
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
