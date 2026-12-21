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
echo zip > "$work/rel/download/v9.0.0/NotHoyo.zip"

# Signs the release in folder $1 as version $2 with key $3, as make sign does.
ssl=/usr/bin/openssl
$ssl ecparam -name secp384r1 -genkey -noout -out "$work/key.pem" 2> /dev/null
$ssl ecparam -name secp384r1 -genkey -noout -out "$work/other.pem" 2> /dev/null
NOTHOYO_RELEASE_KEY=$($ssl ec -in "$work/key.pem" -pubout -outform DER 2> /dev/null | $ssl base64 -A)
export NOTHOYO_RELEASE_KEY
sign() {
  (cd "$1" && { echo "NotHoyo $2"; shasum -a 256 NotHoyo.zip nothoyo.sh; } > NotHoyo.sha256)
  $ssl dgst -sha256 -sign "$3" "$1/NotHoyo.sha256" | $ssl base64 -A > "$1/NotHoyo.sha256.sig"
}
v9="$work/rel/download/v9.0.0"
sign "$v9" 9.0.0 "$work/key.pem"

release v9.0.0
nothoyo update check
check "a newer release is noted" wait_for test -f "$state/available"
same "with its first notes" "v9.0.0
Faster starts Fewer bugs" "$(cat "$state/available")"

same "the installer can ask for the latest" v9.0.0 "$(nothoyo update latest)"
rm "$state/available"
nothoyo update check
sleep 1
check "it looks at most once a day" test ! -f "$state/available"

release v0.9.0
echo v8.0.0 > "$state/available"
rm "$state/last-check"
nothoyo update check
check "an older release clears the note" wait_for test ! -f "$state/available"

fails_ok "and the installer hears of nothing newer" nothoyo update latest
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
check "Update runs the installer, with the zip it checked" \
  sh -c 'case $(cat "$1") in ("--plugin-only file:///"*/NotHoyo.zip) ;; (*) exit 1 ;; esac' - "$work/installed"
check "and clears the note" test ! -f "$state/available"

# Only a release signed with NotHoyo's key, for the version it says it is, gets run.
refused() {
  rm -f "$work/installed"
  printf 'v9.0.0\nnotes\n' > "$state/available"
  (NOTHOYO_UPDATE_ANSWER=Update nothoyo update ask-now)
  check "$1" test ! -f "$work/installed"
}
sign "$v9" 9.0.0 "$work/other.pem"
refused "a release signed with another key isn't installed"
check "and the log says why" grep -q "isn't signed with NotHoyo's key" "$HOME/Library/Logs/NotHoyo/nothoyo-install.log"
sign "$v9" 9.0.0 "$work/key.pem"
echo changed > "$v9/NotHoyo.zip"
refused "nor one whose zip changed after signing"
echo zip > "$v9/NotHoyo.zip"
sign "$v9" 8.0.0 "$work/key.pem"
refused "nor an older release posted as a newer one"
sign "$v9" 9.0.0 "$work/key.pem"
mv "$v9/NotHoyo.sha256.sig" "$work/sig"
refused "nor one with no signature"
mv "$work/sig" "$v9/NotHoyo.sha256.sig"
check "make sign's check passes for a signed release" nothoyo update verify "$v9" 9.0.0
fails_ok "and fails for a test signature against the key built in" sh -c 'NOTHOYO_RELEASES= NOTHOYO_RELEASE_KEY= sh "$1" update verify "$2" 9.0.0' \
  - "$work/bin/nothoyo" "$v9"
rm -f "$state/available" "$state/later-until" "$state/skipped"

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
