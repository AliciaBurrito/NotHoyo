#!/bin/sh
# Checks XXMI Mods against made-up releases in a local folder, signed with a key made here. No GitHub,
# no Wine and no dialogs.
set -u
suite=xxmi
. "$(dirname "$0")/lib.sh"

mkdir -p "$work/bin" "$work/api" "$work/files"
cp "$root/tools/nothoyo" "$work/bin/"
export HOME="$work/home" WINEPREFIX="$work/pfx" NOTPROTON_NOTHOYO_NO_UPDATES=1 NOTHOYO_DRY_RUN=1
export NOTHOYO_XXMI_API="file://$work/api"
nothoyo() { sh "$work/bin/nothoyo" "$@"; }
ssl=/usr/bin/openssl
xxmi="$HOME/Library/Application Support/NotHoyo/XXMI"
gimi="$xxmi/GIMI"

$ssl ecparam -name secp384r1 -genkey -noout -out "$work/key.pem" 2> /dev/null
NOTHOYO_XXMI_KEY=$($ssl ec -in "$work/key.pem" -pubout -outform DER 2> /dev/null | $ssl base64 -A)
export NOTHOYO_XXMI_KEY
$ssl ecparam -name secp384r1 -genkey -noout -out "$work/other.pem" 2> /dev/null

# publish <repo> <zip name> <version> <folder> [key]: a release of that folder, as GitHub's API has it.
publish() {
  zip="$work/files/$2-v$3.zip"
  rm -f "$zip"
  (cd "$4" && /usr/bin/zip -qr "$zip" .)
  sig=$($ssl dgst -sha256 -sign "${5:-$work/key.pem}" "$zip" | $ssl base64 -A)
  mkdir -p "$work/api/repos/$1/releases"
  printf '{"tag_name":"v%s","body":"Fixes.\\r\\n\\r\\n## Signature\\r\\n- %s\\r\\n","assets":[{"name":"%s","browser_download_url":"file://%s"}]}' \
    "$3" "$sig" "${zip##*/}" "$zip" > "$work/api/repos/$1/releases/latest"
}

mkdir -p "$work/libs" "$work/gimi/Core/GIMI" "$work/gimi/Mods/Shipped"
echo "3DMigoto 1" > "$work/libs/d3d11.dll"
echo "compiler 1" > "$work/libs/d3dcompiler_47.dll"
echo "loader" > "$work/libs/3dmloader.dll"
printf '[Loader]\r\ntarget = GenshinImpact.exe\r\nloader = XXMI Launcher.exe\r\n\r\n[Rendering]\r\ntarget = keep\r\n' \
  > "$work/gimi/d3dx.ini"
echo "core 1" > "$work/gimi/Core/GIMI/main.ini"
echo "a mod the package shouldn't bring" > "$work/gimi/Mods/Shipped/mod.ini"
publish SpectrumQT/XXMI-Libs-Package XXMI-PACKAGE 1.4.6 "$work/libs"
publish SilentNightSound/GIMI-Package GIMI-PACKAGE 8.9.4 "$work/gimi"

gi="$work/Genshin Impact Game"
mkdir -p "$gi/GenshinImpact_Data"
touch "$gi/GenshinImpact.exe" "$gi/YuanShen.exe"
mkdir -p "$WINEPREFIX/drive_c/windows/system32"
launch() { nothoyo prelaunch "$gi/${1:-GenshinImpact.exe}"; }
done_playing() { nothoyo postexit 0 "$gi/${1:-GenshinImpact.exe}" > /dev/null; }
loads() { test -f "$gimi/xxmi_d3d11.dll" -a -f "$gimi/d3dcompiler_47.dll"; }
hidden() { test ! -e "$gimi/xxmi_d3d11.dll" -a -f "$gimi/xxmi_d3d11.dll.nothoyo-off" -a -f "$gimi/d3dcompiler_47.dll.nothoyo-off"; }

echo "== off"
launch > /dev/null
check "with XXMI Mods off, nothing is downloaded" test ! -e "$xxmi"

echo "== the first launch"
export NOTPROTON_NOTHOYO_GENSHIN_XXMI=1 CX_GRAPHICS_BACKEND=dxmt
out=$(launch)
check "it says mods come next time" sh -c 'printf "%s\n" "$1" | grep -q "downloading GIMI for Genshin Impact"' - "$out"
same "XXMI's DLLs go in the game's importer folder" "3DMigoto 1
compiler 1" "$(cat "$gimi/xxmi_d3d11.dll" "$gimi/d3dcompiler_47.dll")"
check "along with the importer's own files" test -f "$gimi/Core/GIMI/main.ini" -a -f "$gimi/d3dx.ini"
check "XXMI's d3d11.dll goes in under its own name" test -f "$gimi/xxmi_d3d11.dll" -a ! -e "$gimi/d3d11.dll"
check "and an empty Mods folder, not the package's" test -d "$gimi/Mods" -a ! -e "$gimi/Mods/Shipped"
check "but not the loader, which isn't needed" test ! -e "$gimi/3dmloader.dll"
check "and the versions are noted" grep -qx "1.4.6 8.9.4" "$xxmi/.nothoyo/GIMI"
done_playing

echo "== asking first"
out=$(launch)
check "until the player answers, the DLLs are hidden" hidden
done_playing
check "and back afterwards" loads
check "with nothing left behind" test ! -e "$gimi/xxmi_d3d11.dll.nothoyo-off"
out=$(NOTHOYO_XXMI_ANSWER=no launch)
check "Start without Mods hides them too" hidden
done_playing
out=$(NOTHOYO_XXMI_ANSWER=yes launch)
check "Start with Mods lets them load" loads
check "and says so" sh -c 'printf "%s\n" "$1" | grep -q "starting with GIMI'"'"'s mods"' - "$out"
done_playing
out=$(launch)
check "and it doesn't ask again" loads
done_playing

echo "== d3dx.ini"
launch YuanShen.exe > /dev/null
same "China's Genshin becomes the target, only under [Loader]" "$(printf '[Loader]\r\ntarget = YuanShen.exe\r\nloader = XXMI Launcher.exe\r\n\r\n[Rendering]\r\ntarget = keep\r')" \
  "$(cat "$gimi/d3dx.ini")"
done_playing YuanShen.exe
launch > /dev/null
check "and back to the global one" grep -q '^target = GenshinImpact.exe' "$gimi/d3dx.ini"
done_playing

echo "== Play without Mods"
# A parent with the picked argument after the game, as NotProton's run script has it.
picked() { sh -c 'sh "$0" prelaunch "$1"; :' "$work/bin/nothoyo" "$gi/GenshinImpact.exe" "$1"; }
out=$(picked --plain)
check "picking it hides the DLLs for this launch" hidden
check "without asking or telling the player anything" sh -c 'printf "%s\n" "$1" | grep -q "picked Play without Mods" && ! printf "%s\n" "$1" | grep -q "dialog"' - "$out"
done_playing
check "and they're back once the game closes" loads
check "mods stay on for the next launch" sh -c 'out=$(sh "$1" prelaunch "$2"); test -f "$3"' - "$work/bin/nothoyo" "$gi/GenshinImpact.exe" "$gimi/xxmi_d3d11.dll"
picked --nothoyo-something-else > /dev/null
check "another argument doesn't count" loads
nothoyo prelaunch "$gi/GenshinImpact.exe --plain" > /dev/null 2>&1
check "neither does the marker inside the game's own path" loads
done_playing

echo "== without mods"
out=$(CX_GRAPHICS_BACKEND=d3dmetal launch)
check "on D3DMetal they're hidden" hidden
check "and the player is told why" sh -c 'printf "%s\n" "$1" | grep -q "GIMI Mod Support only works with DXMT"' - "$out"
done_playing
check "and back afterwards" loads
echo "someone else's" > "$gimi/xxmi_d3d11.dll"
out=$(launch)
check "a changed DLL is hidden" hidden
check "and the player is told" sh -c 'printf "%s\n" "$1" | grep -q "GIMI.s files for Genshin Impact have changed"' - "$out"
done_playing
check "once the game closes, the signed copy replaces it" \
  sh -c 'test "$(cat "$1/xxmi_d3d11.dll")" = "3DMigoto 1" && test ! -e "$1/xxmi_d3d11.dll.nothoyo-off"' - "$gimi"
rm "$gimi/d3dcompiler_47.dll"
launch > /dev/null
done_playing
check "a missing one is fetched again too" test -f "$gimi/d3dcompiler_47.dll"
out=$(launch)
check "after which mods load" loads
done_playing

rm "$gimi/d3dx.ini"
launch > /dev/null
check "without d3dx.ini there are no mods" hidden
done_playing
check "and it comes back once the game closes" grep -q '^target = GenshinImpact.exe' "$gimi/d3dx.ini"
mv "$xxmi/.nothoyo/GIMI" "$work/note"
launch > /dev/null
check "DLLs NotHoyo has no note of are hidden" hidden
done_playing
check "and downloaded again" sh -c 'cmp -s "$1" "$2" && test -f "$3"' - "$work/note" "$xxmi/.nothoyo/GIMI" "$gimi/xxmi_d3d11.dll"

echo "== updates"
# NotHoyo sets the target itself, so switching it to China's Genshin doesn't count as the player's change.
launch YuanShen.exe > /dev/null
done_playing YuanShen.exe
echo "the player's own shader" > "$gimi/Core/GIMI/mine.ini"
echo "old" > "$work/gimi/Core/GIMI/old.ini"
printf 'new = setting\r\n' >> "$work/gimi/d3dx.ini"
publish SilentNightSound/GIMI-Package GIMI-PACKAGE 8.9.41 "$work/gimi"
nothoyo xxmi update "$gi/GenshinImpact.exe" > /dev/null 2>&1
check "a d3dx.ini the player never changed is updated" grep -q "^new = setting" "$gimi/d3dx.ini"
check "with nothing left next to it" test ! -e "$gimi/d3dx.ini.new"
rm "$work/gimi/Core/GIMI/old.ini"
printf 'the player'"'"'s own\r\n' > "$gimi/d3dx.ini"
echo "mine" > "$gimi/Mods/mine.ini"
echo "core 2" > "$work/gimi/Core/GIMI/main.ini"
echo "3DMigoto 2" > "$work/libs/d3d11.dll"
publish SpectrumQT/XXMI-Libs-Package XXMI-PACKAGE 1.4.7 "$work/libs"
publish SilentNightSound/GIMI-Package GIMI-PACKAGE 8.9.5 "$work/gimi"
nothoyo xxmi update "$gi/GenshinImpact.exe" > /dev/null 2>&1
check "a new release gets installed" grep -qx "1.4.7 8.9.5" "$xxmi/.nothoyo/GIMI"
same "with its files" "3DMigoto 2
core 2" "$(cat "$gimi/xxmi_d3d11.dll" "$gimi/Core/GIMI/main.ini")"
check "keeping a d3dx.ini the player changed" grep -q "the player's own" "$gimi/d3dx.ini"
check "with the new one next to it" cmp -s "$gimi/d3dx.ini.new" "$work/gimi/d3dx.ini"
check "a file the importer dropped is gone" test ! -e "$gimi/Core/GIMI/old.ini"
check "but not one the player added" test -f "$gimi/Core/GIMI/mine.ini"
check "and their mods" test -f "$gimi/Mods/mine.ini"
same "with nothing new, nothing is downloaded" "nothoyo: GIMI is up to date (1.4.7 8.9.5)" \
  "$(nothoyo xxmi update "$gi/GenshinImpact.exe" 2>&1)"
echo "3DMigoto 3" > "$work/libs/d3d11.dll"
publish SpectrumQT/XXMI-Libs-Package XXMI-PACKAGE 1.4.8 "$work/libs" "$work/other.pem"
fails_ok "a release signed by another key is refused" nothoyo xxmi update "$gi/GenshinImpact.exe" 2> /dev/null
same "and the last good one stays" "3DMigoto 2" "$(cat "$gimi/xxmi_d3d11.dll")"
# Only a local file can stand in for GitHub. This curl notes the web address it's asked for and fails.
mkdir -p "$work/netbin"
printf '#!/bin/sh\nfor a; do case "$a" in (http*) echo "$a" >> "%s" ;; esac; done\nexit 22\n' "$work/asked" \
  > "$work/netbin/curl"
chmod +x "$work/netbin/curl"
(PATH="$work/netbin:$PATH" NOTHOYO_XXMI_API=https://example.invalid nothoyo xxmi update "$gi/GenshinImpact.exe" > /dev/null 2>&1)
check "a web address can't stand in for GitHub" sh -c 'grep -q "^https://api.github.com/" "$1" && ! grep -q example.invalid "$1"' - "$work/asked"
check "with no download left behind" sh -c 'test -z "$(find "$1" -maxdepth 1 -name ".download.*")"' - "$xxmi"
check "or a lock" test ! -e "$xxmi/.nothoyo/GIMI.lock"

echo "== once a day"
touch -t 202001010000 "$xxmi/.nothoyo/GIMI.checked"
publish SpectrumQT/XXMI-Libs-Package XXMI-PACKAGE 1.4.9 "$work/libs"
done_playing
check "a day later, closing the game checks again" grep -qx "1.4.9 8.9.5" "$xxmi/.nothoyo/GIMI"
publish SpectrumQT/XXMI-Libs-Package XXMI-PACKAGE 1.5.0 "$work/libs"
done_playing
check "but not twice in a day" grep -qx "1.4.9 8.9.5" "$xxmi/.nothoyo/GIMI"

echo "== other games"
zzz="$work/ZZZ"
mkdir -p "$zzz"
touch "$zzz/ZenlessZoneZero.exe"
nothoyo prelaunch "$zzz/ZenlessZoneZero.exe" > /dev/null
check "a game with XXMI Mods off gets nothing" test ! -e "$xxmi/ZZMI"
check "Petit Planet has no XXMI" sh -c 'sh "$1" xxmi update /x/PetitPlanet.exe 2> /dev/null; test $? = 2' - "$work/bin/nothoyo"

echo "== downloading ahead"
mkdir -p "$work/zzmi" "$work/himi"
printf '[Loader]\r\ntarget = ZenlessZoneZero.exe\r\n' > "$work/zzmi/d3dx.ini"
publish leotorrez/ZZMI-Package ZZMI-PACKAGE 2.1.0 "$work/zzmi"
touch "$work/BH3.exe"
check "it never fails, even for a game with no release" nothoyo xxmi get "$work/BH3.exe" "$zzz/ZenlessZoneZero.exe" /x/PetitPlanet.exe
check "a game whose row is still off gets its files" test -f "$xxmi/ZZMI/xxmi_d3d11.dll"
check "a game with no release has none" test ! -e "$xxmi/.nothoyo/HIMI"

echo "== trying again"
try_again() { NOTPROTON_TARGET="$work/BH3.exe" nothoyo button 1 NOTPROTON_NOTHOYO_HONKAI3_XXMI_DOWNLOAD 0; }
fails_ok "Try Again fails while there's still no release" try_again
mkdir "$xxmi/.nothoyo/HIMI.lock"
printf '[Loader]\r\ntarget = BH3.exe\r\n' > "$work/himi/d3dx.ini"
publish leotorrez/HIMI-Package HIMI-PACKAGE 1.0.0 "$work/himi"
check "it doesn't start a second download" try_again
check "while one is still going" test ! -e "$xxmi/.nothoyo/HIMI"
# A shutdown can leave a lock behind. It stops counting once its process is gone or it's half an hour old.
echo 999999 > "$xxmi/.nothoyo/HIMI.lock/pid"
mkdir "$xxmi/.download.HIMI.old"
nothoyo xxmi get "$work/BH3.exe"
check "a download that was cut off starts over" test -f "$xxmi/.nothoyo/HIMI" -a ! -e "$xxmi/.nothoyo/HIMI.lock"
check "and what it left is cleared" test ! -e "$xxmi/.download.HIMI.old"
rm -r "$xxmi/.nothoyo/HIMI" "$xxmi/HIMI"
mkdir "$xxmi/.nothoyo/HIMI.lock"
touch -t 202001010000 "$xxmi/.nothoyo/HIMI.lock"
# A dialog stand-in that notes the message, to check what the player is told.
mkdir -p "$work/says"
printf '#!/bin/sh\nprintf "%%s\\n" "$2" > "%s/said"\n' "$work" > "$work/says/osascript"
chmod +x "$work/says/osascript"
try_again_said() ( PATH="$work/says:$PATH"; try_again )
check "then it downloads XXMI" try_again_said
check "and names HIMI, saying to reopen Properties to turn it on" grep -q "^HIMI Mod Support is ready.*open it again to turn it on" "$work/said"
check "which hides its row" test -f "$xxmi/.nothoyo/HIMI"
check "and leaves no lock behind" test ! -e "$xxmi/.nothoyo/HIMI.lock"

echo "== Star Rail"
sr="$work/Star Rail Games"
srmi="$xxmi/SRMI"
mkdir -p "$sr" "$work/srmi/Core/SRMI"
touch "$sr/StarRail.exe"
printf '[Loader]\r\ntarget = StarRail.exe\r\nloader = XXMI Launcher.exe\r\n' > "$work/srmi/d3dx.ini"
echo "core 1" > "$work/srmi/Core/SRMI/main.ini"
# SRMI's zip isn't named like the others, so a GIMI-style name must not be picked up.
publish SpectrumQT/SRMI-Package SRMI-PACKAGE 2.4.3 "$work/srmi"
fails_ok "a zip named like the other importers isn't used" nothoyo xxmi update "$sr/StarRail.exe"
publish SpectrumQT/SRMI-Package SRMI-TEST-PACKAGE 2.4.3 "$work/srmi"
check "SRMI's own zip is" nothoyo xxmi update "$sr/StarRail.exe"
check "with the shared DLLs" test -f "$srmi/xxmi_d3d11.dll" -a -f "$srmi/d3dcompiler_47.dll"
check "and SRMI's files" test -f "$srmi/Core/SRMI/main.ini" -a -d "$srmi/Mods"
out=$(NOTPROTON_NOTHOYO_STARRAIL_XXMI=1 NOTHOYO_XXMI_ANSWER=yes nothoyo prelaunch "$sr/StarRail.exe")
check "with the row on, Star Rail starts with mods" sh -c 'printf "%s" "$1" | grep -q "starting with SRMI" ' - "$out"
check "and its DLLs stay where NotProton loads them" test -f "$srmi/xxmi_d3d11.dll"
check "with the right exe in d3dx.ini" grep -q "^target = StarRail.exe" "$srmi/d3dx.ini"
out=$(NOTPROTON_NOTHOYO_STARRAIL_XXMI=1 CX_GRAPHICS_BACKEND=d3dmetal nothoyo prelaunch "$sr/StarRail.exe")
check "on D3DMetal it starts without them" test ! -e "$srmi/xxmi_d3d11.dll" -a -f "$srmi/xxmi_d3d11.dll.nothoyo-off"
nothoyo postexit 0 "$sr/StarRail.exe" > /dev/null
check "and they come back once it closes" test -f "$srmi/xxmi_d3d11.dll" -a ! -e "$srmi/xxmi_d3d11.dll.nothoyo-off"
check "the other games' files are left alone" test -f "$xxmi/HIMI/xxmi_d3d11.dll" -a -f "$gimi/xxmi_d3d11.dll"

finish
