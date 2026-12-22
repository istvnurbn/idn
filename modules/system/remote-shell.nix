# tmux and mosh, for shells from the phone (Prompt 3) and anywhere else a
# connection drops. tmux keeps the work: a session outlives every connection
# to it. mosh keeps the connection: it rides out sleep, a locked phone and a
# change of network, which plain SSH doesn't.
#
# A mosh login lands in tmux's `main` session, attached or created, so the
# phone opens where it left off, and detaching (C-b d) ends the login.
# Prompt's Startup Command can't do this: with mosh it runs only during the
# SSH handshake, before mosh-server starts its own shell. A plain SSH login
# stays a plain shell, the way in when tmux itself is the problem.
#
# Nothing to persist on impermanent hosts: the config is /etc/tmux.conf, the
# socket lives in /run/user/<uid> (a tmpfs), and mosh keeps no state. The
# sessions end at a reboot, so work belongs in persisted folders (~/idn).
{
  den.aspects.remote-shell.nixos = {
    programs.tmux = {
      enable = true;
      baseIndex = 1; # windows 1-9 match the number row
      clock24 = true;
      escapeTime = 10; # Esc in vim; the 500 ms default lags
      historyLimit = 50000; # mosh keeps no scrollback: tmux's is the only one
      # 256 colours and italics; the default, screen, has 8 colours
      terminal = "tmux-256color";
      # secureSocket stays on, its default: the socket lives in
      # /run/user/<uid>. Its description says that doesn't survive logout,
      # but logind keeps a session (and the user's runtime folder) while tmux
      # still runs in it, as vm-server checks.
      extraConfig = ''
        # The wheel scrolls (into copy mode), a click picks a window or pane.
        # Hold Shift to select text the terminal's way.
        set -g mouse on
        # Page Up scrolls back without the prefix: Prompt on the iPhone sends
        # nothing for a swipe, but its keyboard can have Page Up and Page Down
        # keys. Paging down to the bottom leaves copy mode (-e). Full-screen
        # programs (less, vim) still get the key.
        bind -n PPage if -F '#{alternate_on}' 'send PPage' 'copy-mode -eu'
        set -g renumber-windows on
        # A tmux copy reaches the phone's clipboard. tmux sends it as
        # `52;;<text>`, and mosh drops all but `52;c;<text>`. %p1%.0s prints
        # nothing, but tmux deletes an Ms that doesn't use both parameters.
        set -as terminal-overrides ',xterm*:Ms=\E]52;c%p1%.0s;%p2%s\007'
        # Which host is this? Short, for a phone's ~50 columns
        set -g status-right '#h %H:%M'
      '';
    };

    programs.mosh = {
      enable = true;
      # The phone always comes over Tailscale, and tailscale0 is trusted
      # (services/tailscale.nix): no port to open, and semaphore's mosh stays
      # off the internet.
      openFirewall = false;
    };

    # /etc/zshrc, ahead of ~/.zshrc. $(<file) reads without a fork, which
    # every interactive shell on the host pays for.
    programs.zsh.interactiveShellInit = ''
      if [[ -z $TMUX && $(</proc/$PPID/comm) == mosh-server ]]; then
        exec tmux new -A -s main
      fi
    '';
  };
}
