# Fails when picard-ini-filter.sh, the git filter for steve's Picard.ini, would
# let a per-machine line (window layout, MusicBrainz login, CD drive, e-mail)
# into a commit, or lose one on checkout. Runs under bash with gawk and under
# dash with one-true-awk, the awk the Mac's /usr/bin/awk comes from.
#
#   nix build .#checks.aarch64-darwin.picard-ini-filter
{
  den,
  inputs,
  lib,
  ...
}: {
  flake.checks = lib.genAttrs den.systems (system: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
  in {
    picard-ini-filter = pkgs.runCommand "picard-ini-filter" {nativeBuildInputs = [pkgs.shellcheck];} ''
      filter=${../steve/picard-ini-filter.sh}
      shellcheck --shell=sh "$filter"

      cat > fixture.ini <<'EOF'
      [application]
      version=3.0.5.final0

      [persist]
      geometry_MainWindow=@ByteArray(abc)
      oauth_refresh_token=FAKE-TOKEN
      current_directory=/run/media/steve/LaCie
      setup_wizard_completed=true
      tutorial_steps_shown=a, b

      [plugin.910bba9b]
      keep_only_tags_list=a

      [setting]
      cd_lookup_device=/dev/sr0
      move_files_to=/home/steve/Music
      rating_user_email=someone@example.invalid
      va_name=Various Artists
      EOF
      sed 's|^move_files_to=/home/|move_files_to=/Users/|' fixture.ini > want.ini
      lines() { awk '/^\[/ { s = $0; next } NF { print s "\t" $0 }' "$1" | sort; }

      for run in "${pkgs.bash}/bin/bash ${pkgs.gawk}/bin/gawk" "${pkgs.dash}/bin/dash ${pkgs.nawk}/bin/nawk"; do
        set -- $run
        fail() { echo "FAIL under $run: $*" >&2; exit 1; }
        export HOME=$PWD/home-''${1##*/}
        mkdir -p "$HOME/.config/MusicBrainz" "$HOME/bin"
        ln -sf "$2" "$HOME/bin/awk"
        saved=$HOME/.config/MusicBrainz/Picard.local.ini
        f() { PATH=$HOME/bin:$PATH "$1" "$filter" "$3"; }

        f "$@" clean < fixture.ini > clean.ini
        if grep -E '^(geometry_|oauth_|current_directory|cd_lookup_device|rating_user_email)' clean.ini; then
          fail "a per-machine line reached the commit"
        fi
        for want in setup_wizard_completed=true 'tutorial_steps_shown=a, b' keep_only_tags_list=a \
          'va_name=Various Artists' move_files_to=/Users/steve/Music; do
          grep -qxF "$want" clean.ini || fail "commit lost or kept wrong: $want"
        done

        f "$@" smudge < clean.ini > smudged.ini
        diff <(lines want.ini) <(lines smudged.ini) || fail "checkout didn't restore every line in its section"
        f "$@" clean < smudged.ini | cmp -s - clean.ini || fail "clean(smudge(x)) differs from clean(x)"

        cp "$saved" saved.before
        f "$@" clean < clean.ini > /dev/null
        cmp -s saved.before "$saved" || fail "a clean without per-machine lines replaced the saved copy"

        printf '[persist]\tsetup_wizard_completed=false\n' >> "$saved"
        f "$@" smudge < clean.ini > again.ini
        [ "$(grep -c '^setup_wizard_completed=' again.ini)" = 1 ] || fail "a saved line that is now shared came back twice"

        rm "$saved"
        f "$@" smudge < clean.ini | cmp -s - clean.ini || fail "without a saved copy, checkout changed the file"
      done
      touch $out
    '';
  });
}
