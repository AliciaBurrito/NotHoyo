#!/bin/sh
# Checks `nothoyo update` against made-up releases in a local folder, answering its question itself,
# so nothing goes to GitHub and no dialog shows.
set -u
suite=update
. "$(dirname "$0")/lib.sh"

mkdir -p "$work/bin" "$work/rel/download/v9.0.0"
cp "$root/tools/nothoyo" "$work/bin/"
echo 1.0.0 > "$work/bin/VERSION"
state="$work/state"
export HOME="$work/home" NOTHOYO_UPDATE_STATE="$state" NOTHOYO_RELEASES="file://$work/rel"
# Variables set in front of a function stay set after it, hence the brackets around those calls.
nothoyo() { sh "$work/bin/nothoyo" "$@"; }

# A release, as GitHub's API gives it.
release() {
  printf '{"tag_name":"%s","body":"## What'"'"'s new\\r\\n- Faster starts\\r\\n- Fewer bugs\\r\\n- More"}' "$1" \
    > "$work/rel/latest.json"
}
export NOTHOYO_RELEASES_API="file://$work/rel/latest.json"
# Its installer notes how it was run.
printf 'echo "$* $NOTHOYO_ZIP" > "%s"\n' "$work/installed" > "$work/rel/download/v9.0.0/nothoyo.sh"

release v9.0.0
nothoyo update check
check "a newer release is noted" wait_for test -f "$state/available"
same "with its first notes" "v9.0.0
Faster starts Fewer bugs" "$(cat "$state/available")"

rm "$state/available"
nothoyo update check
sleep 1
check "it looks at most once a day" test ! -f "$state/available"

release v0.9.0
echo v8.0.0 > "$state/available"
rm "$state/last-check"
nothoyo update check
check "an older release clears the note" wait_for test ! -f "$state/available"

rm "$state/last-check"
(NOTPROTON_NOTHOYO_NO_UPDATES=1 nothoyo update check)
check "the shortcut's row turns it off" test ! -f "$state/last-check"

printf 'v9.0.0\nnotes\n' > "$state/available"
(NOTHOYO_UPDATE_ANSWER="Skip This Version" nothoyo update ask-now)
same "Skip This Version" 9.0.0 "$(cat "$state/skipped" 2> /dev/null)"
(NOTHOYO_UPDATE_ANSWER=Update nothoyo update ask-now)
check "a skipped version isn't asked about again" test ! -f "$work/installed"
rm "$state/skipped"

(NOTHOYO_UPDATE_ANSWER=Later nothoyo update ask-now)
check "Later waits a few days" test "$(cat "$state/later-until")" -gt $(($(date +%s) + 2 * 86400))
(NOTHOYO_UPDATE_ANSWER=Update nothoyo update ask-now)
check "and isn't asked about meanwhile" test ! -f "$work/installed"
rm "$state/later-until"

# Update runs that release's installer for the plugin only, with that release's zip.
(NOTHOYO_UPDATE_ANSWER=Update nothoyo update ask-now)
same "Update runs the installer" "--plugin-only file://$work/rel/download/v9.0.0/NotHoyo.zip" \
  "$(cat "$work/installed" 2> /dev/null)"
check "and clears the note" test ! -f "$state/available"

# A question already up isn't asked again by a second game closing.
printf 'v9.0.0\nnotes\n' > "$state/available"
mkdir "$state/asking" && echo $$ > "$state/asking/pid"
(NOTHOYO_UPDATE_ANSWER="Skip This Version" nothoyo update ask-now)
check "one question at a time" test ! -f "$state/skipped"
echo 999999 > "$state/asking/pid"
(NOTHOYO_UPDATE_ANSWER="Skip This Version" nothoyo update ask-now)
check "unless the one asking is gone" test -f "$state/skipped"
check "and it tidies up after" test ! -e "$state/asking"
rm "$state/skipped"

# update offer asks on its own, after the game's session has ended.
printf 'v9.0.0\nnotes\n' > "$state/available"
(NOTHOYO_UPDATE_ANSWER="Skip This Version" nothoyo update offer)
check "offer asks" wait_for test -f "$state/skipped"

# The Check for Updates button looks right away, even after a skip or a Later.
release v9.0.0
rm -f "$work/installed" "$state/available" "$state/later-until"
echo 9.0.0 > "$state/skipped"
touch "$state/last-check"
(NOTHOYO_UPDATE_ANSWER=Update NOTPROTON_TARGET=/x/StarRail.exe nothoyo button 1 NOTPROTON_NOTHOYO_TOOLS 1)
check "Check for Updates offers a skipped version" test -f "$work/installed"
check "and forgets the skip" test ! -f "$state/skipped"
release v1.0.0
rm -f "$work/installed"
check "with nothing newer, it just says so" \
  sh -c 'NOTPROTON_TARGET=/x/StarRail.exe sh "$1" button 1 NOTPROTON_NOTHOYO_TOOLS 1' - "$work/bin/nothoyo"
check "and installs nothing" test ! -f "$work/installed"
(NOTHOYO_RELEASES_API="file://$work/rel/missing.json" nothoyo update now)
check "a check that can't reach GitHub fails" test $? -ne 0
fails_ok "a button NotHoyo doesn't have" sh -c 'NOTPROTON_TARGET=/x/StarRail.exe sh "$1" button 1 NOTPROTON_NOTHOYO_TOOLS 7' - "$work/bin/nothoyo"
fails_ok "or a button without a program" nothoyo button 1 NOTPROTON_NOTHOYO_TOOLS 1

finish
