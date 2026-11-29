# Git clean/smudge filter for Picard.ini. idn's .gitattributes picks the file;
# dotfiles/gitconfig runs this file from ~/idn, so the filter definition, this
# script and Picard.ini always come from the same checkout.
#
#   clean   live file in, committed file out. Lines that belong to this
#           machine are cut out and kept in $saved instead, and /home/ in the
#           path settings becomes /Users/ (NixOS aliases it, apps/media.nix).
#   smudge  committed file in, live file out, with $saved's lines put back,
#           so a pull or checkout doesn't reset them.
#
# This machine's lines: [persist] (window layout, MusicBrainz login, last
# folder, update state) except the two "already set up" flags, and these
# [setting] keys: the CD drive (when it's absent, Picard picks the right one
# for the OS) and the e-mail and keys. modules/checks/picard-ini-filter.nix
# tests both directions.
set -eu
saved=$HOME/.config/MusicBrainz/Picard.local.ini
keys='^(cd_lookup_device|rating_user_email|acoustid_apikey|listenbrainz_token|proxy_password)='
shared='^(setup_wizard_completed|tutorial_steps_shown)='
mine='function mine(s, l) { return (s == "[persist]" && l ~ /=/ && l !~ shared) || l ~ keys }'

case "${1-}" in
clean)
  tmp=$(mktemp "$saved.XXXXXX")
  awk -v keys="$keys" -v shared="$shared" -v out="$tmp" "$mine"'
    /^\[/ { section = $0 }
    /^(move_files_to|starting_directory_path|autobackup_directory)=\/home\// { sub(/=\/home\//, "=/Users/") }
    mine(section, $0) { print section "\t" $0 > out; next }
    { print }
  '
  # A file without any (a checkout that skipped smudge) keeps the old copy.
  if [ -s "$tmp" ]; then mv -f "$tmp" "$saved"; else rm -f "$tmp"; fi
  ;;
smudge)
  awk -v keys="$keys" -v shared="$shared" -v saved="$saved" "$mine"'
    BEGIN {
      while ((getline line < saved) > 0) {
        tab = index(line, "\t")
        s = substr(line, 1, tab - 1)
        l = substr(line, tab + 1)
        if (!mine(s, l)) continue # shared since it was saved: the commit has it
        if (!(s in kept)) order[++n] = s
        kept[s] = kept[s] l "\n"
      }
    }
    function restore(s) { if (s in kept) { printf "%s", kept[s]; delete kept[s] } }
    /^\[/ { section = $0; print; restore(section); next }
    mine(section, $0) { next }
    { print }
    END { for (i = 1; i <= n; i++) if (order[i] in kept) { print ""; print order[i]; restore(order[i]) } }
  '
  ;;
*)
  echo "usage: picard-ini-filter.sh clean|smudge" >&2
  exit 2
  ;;
esac
