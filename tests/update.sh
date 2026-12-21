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

# The Check for Updates button checks right away, even after a skip or a Later.
release v9.0.0
rm -f "$work/installed" "$state/available" "$state/later-until"
echo 9.0.0 > "$state/skipped"
touch "$state/last-check"
(NOTHOYO_UPDATE_ANSWER=Update NOTPROTON_TARGET=/x/StarRail.exe nothoyo button 1 NOTPROTON_NOTHOYO_SUPPORT 1)
check "Check for Updates offers a skipped version" test -f "$work/installed"
check "and forgets the skip" test ! -f "$state/skipped"
release v1.0.0
rm -f "$work/installed"
check "with nothing newer, it just says so" \
  sh -c 'NOTPROTON_TARGET=/x/StarRail.exe sh "$1" button 1 NOTPROTON_NOTHOYO_SUPPORT 1' - "$work/bin/nothoyo"
check "and installs nothing" test ! -f "$work/installed"
(NOTHOYO_RELEASES_API="file://$work/rel/missing.json" nothoyo update now)
check "a check that can't reach GitHub fails" test $? -ne 0
# Only a local file can stand in for GitHub. This curl notes the web address it's asked for and fails.
mkdir -p "$work/netbin"
printf '#!/bin/sh\nfor a; do case "$a" in (http*) echo "$a" >> "%s" ;; esac; done\nexit 22\n' "$work/asked" \
  > "$work/netbin/curl"
chmod +x "$work/netbin/curl"
(PATH="$work/netbin:$PATH" NOTHOYO_RELEASES_API=https://example.invalid/latest.json nothoyo update now)
same "a web address can't stand in for GitHub" \
  https://api.github.com/repos/AliciaBurrito/NotHoyo/releases/latest "$(cat "$work/asked" 2> /dev/null)"
fails_ok "a button NotHoyo doesn't have" sh -c 'NOTPROTON_TARGET=/x/StarRail.exe sh "$1" button 1 NOTPROTON_NOTHOYO_SUPPORT 7' - "$work/bin/nothoyo"
fails_ok "or a button without a program" nothoyo button 1 NOTPROTON_NOTHOYO_SUPPORT 1

# About shows what's installed. The stand-in saves the alert's title and rows, or the plain
# dialog's text, and answers with $work/pick (copy, ok, or nothing as if AppKit failed).
hyp="$work/hyp"
mkdir -p "$hyp/1.9.0.1" "$hyp/1.20.1.392" "$hyp/games/zzz" "$hyp/games/sr" "$work/about"
touch "$hyp/launcher.exe" "$hyp/games/zzz/ZenlessZoneZero.exe" "$hyp/games/sr/StarRail.exe"
printf '[general]\r\ngame_version=3.4.0\r\n' > "$hyp/games/zzz/config.ini"
xstate="$HOME/Library/Application Support/NotHoyo/XXMI/.nothoyo"
mkdir -p "$xstate" && printf '1.5.2 2.4.1\nhashes\n' > "$xstate/ZZMI"
cat > "$work/about/osascript" <<EOF
#!/bin/sh
if [ "\$1" = -l ]; then
  title=\$4
  shift 7
  printf '%s\n' "\$title" "\$@" > "$work/shown"
  cat "$work/pick"
else
  printf '%s' "\$2" > "$work/shown"
  echo 1
fi
EOF
printf '#!/bin/sh\ncat > "%s/copied"\n' "$work" > "$work/about/pbcopy"
chmod +x "$work/about/osascript" "$work/about/pbcopy"
about() { (PATH="$work/about:$PATH" NOTPROTON_TARGET="$1" nothoyo button 1 "$2" 0); }
t=$(printf '\t')

echo copy > "$work/pick"
about "$hyp/games/zzz/ZenlessZoneZero.exe" NOTPROTON_NOTHOYO_SUPPORT
same "About lists a game's versions" "NotHoyo 1.0.0
HoYoPlay${t}Unknown
Zenless Zone Zero${t}3.4.0
-
ZZMI${t}2.4.1
XXMI Libraries${t}1.5.2" "$(cat "$work/shown")"
same "and Copy puts them on the clipboard as text" "NotHoyo 1.0.0
HoYoPlay | Unknown
Zenless Zone Zero | 3.4.0

ZZMI | 2.4.1
XXMI Libraries | 1.5.2" "$(cat "$work/copied")"

rm -f "$work/copied" "$xstate/ZZMI"
echo ok > "$work/pick"
about "$hyp/games/zzz/ZenlessZoneZero.exe" NOTPROTON_NOTHOYO_SUPPORT
check "OK copies nothing" test ! -e "$work/copied"
check "and ZZMI that isn't downloaded says so" grep -qx "ZZMI${t}Not Installed" "$work/shown"

mkdir -p "$work/bin/patch" && touch "$work/bin/patch/jadeite.exe"
about "$hyp/games/sr/StarRail.exe" NOTPROTON_NOTHOYO_SUPPORT
same "Star Rail adds SRMI and the patcher, whose version may not be noted yet" "NotHoyo 1.0.0
HoYoPlay${t}Unknown
Honkai: Star Rail${t}Unknown
-
SRMI${t}Not Installed
Star Rail Patcher${t}Unknown" "$(cat "$work/shown")"

echo 1.1 > "$work/bin/patch/version"
about "$hyp/launcher.exe" NOTPROTON_NOTHOYO_HOYOPLAY_SUPPORT
same "HoYoPlay's shows its newest version folder" "NotHoyo 1.0.0
HoYoPlay${t}1.20.1.392
Star Rail Patcher${t}1.1
-" "$(cat "$work/shown")"

# Without AppKit, the same list goes in a plain dialog, whose Copy still works.
: > "$work/pick"
about "$hyp/launcher.exe" NOTPROTON_NOTHOYO_HOYOPLAY_SUPPORT
same "a plain dialog stands in" "NotHoyo 1.0.0
HoYoPlay | 1.20.1.392
Star Rail Patcher | 1.1" "$(cat "$work/shown")"
same "and copies the same text" "$(cat "$work/shown")" "$(cat "$work/copied")"

finish
