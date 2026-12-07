#!/bin/sh
# Checks what `nothoyo prelaunch` and `postexit` do around a game and around HoYoPlay, with a
# made-up prefix and game folder. The analytics servers count as blocked, so no dialog shows.
set -u
suite=prelaunch
. "$(dirname "$0")/lib.sh"

mkdir -p "$work/bin"
cp "$root/tools/nothoyo" "$work/bin/"
nothoyo() { sh "$work/bin/nothoyo" "$@"; }

# Every server blocked, in a hosts file of our own. Without that, prelaunch would ask about it
# in a real dialog, so the test stops there.
touch "$work/hosts"
export HOME="$work/home" NOTHOYO_HOSTS_FILE="$work/hosts" NOTHOYO_HOSTS_AS=sh NOTPROTON_NOTHOYO_NO_UPDATES=1
nothoyo hosts block
nothoyo hosts check || { echo "FAIL: couldn't block the servers in the test's hosts file"; exit 1; }
export WINEPREFIX="$work/pfx"
mkdir -p "$WINEPREFIX/drive_c/windows/system32"

gi="$work/Genshin Impact Game"
data="$gi/GenshinImpact_Data"
mkdir -p "$data/Plugins"
touch "$gi/GenshinImpact.exe" "$data/upload_crash.exe" "$data/Plugins/crashreport.exe" "$data/Plugins/vulkan-1.dll"
echo driver > "$gi/HoYoKProtect.sys"

check "prelaunch" sh -c 'sh "$1" prelaunch "$2" > /dev/null' - "$work/bin/nothoyo" "$gi/GenshinImpact.exe"
check "copies the game's driver into system32" cmp -s "$gi/HoYoKProtect.sys" "$WINEPREFIX/drive_c/windows/system32/HoYoKProtect.sys"
for f in upload_crash.exe Plugins/crashreport.exe Plugins/vulkan-1.dll; do
  check "hides $f" test -f "$data/$f.nothoyo-bak" -a ! -f "$data/$f"
done
check "postexit" sh -c 'sh "$1" postexit 0 "$2" > /dev/null' - "$work/bin/nothoyo" "$gi/GenshinImpact.exe"
for f in upload_crash.exe Plugins/crashreport.exe Plugins/vulkan-1.dll; do
  check "puts $f back" test -f "$data/$f" -a ! -f "$data/$f.nothoyo-bak"
done

# A file an update brought back while it was hidden stays, as the newer copy.
nothoyo prelaunch "$gi/GenshinImpact.exe" > /dev/null
echo new > "$data/Plugins/crashreport.exe"
nothoyo postexit 0 "$gi/GenshinImpact.exe" > /dev/null
same "an updated file isn't swapped for the hidden one" new "$(cat "$data/Plugins/crashreport.exe")"
check "and the hidden copy is gone" test ! -e "$data/Plugins/crashreport.exe.nothoyo-bak"

# HDR goes in through the prefix's Wine, which is stood in for here.
printf '#!/bin/sh\necho "$@" >> "%s"\n' "$work/wine.log" > "$work/wine"
chmod +x "$work/wine"
(
  export NOTPROTON_NOTHOYO_GENSHIN_HDR=1 WINELOADER="$work/wine" WINESERVER="$work/wine"
  nothoyo prelaunch "$gi/GenshinImpact.exe" > /dev/null
)
same "HDR on for Genshin" "reg add HKCU\\Software\\miHoYo\\Genshin Impact /v WINDOWS_HDR_ON_h3132281285 /t REG_DWORD /d 1 /f
-k
-w" "$(cat "$work/wine.log" 2> /dev/null)"
nothoyo postexit 0 "$gi/GenshinImpact.exe" > /dev/null

# A game with nothing to hide or copy.
pp="$work/Petit Planet Game"
mkdir -p "$pp/PetitPlanet_Data"
touch "$pp/PetitPlanet.exe"
echo driver > "$pp/HoYoKProtect.sys"
rm -f "$WINEPREFIX/drive_c/windows/system32/HoYoKProtect.sys"
check "prelaunch for Petit Planet" sh -c 'sh "$1" prelaunch "$2" > /dev/null' - "$work/bin/nothoyo" "$pp/PetitPlanet.exe"
check "leaves system32 alone" test ! -f "$WINEPREFIX/drive_c/windows/system32/HoYoKProtect.sys"

# Around HoYoPlay there's nothing to untick and no Steam to sync with, which is fine.
check "prelaunch for HoYoPlay" nothoyo prelaunch "$work/HoYoPlay/launcher.exe"
check "postexit for HoYoPlay" nothoyo postexit 0 "$work/HoYoPlay/launcher.exe"

fails_ok "prelaunch without a game" sh -c 'sh "$1" prelaunch 2> /dev/null' - "$work/bin/nothoyo"
fails_ok "postexit without a game" sh -c 'sh "$1" postexit 0 2> /dev/null' - "$work/bin/nothoyo"

finish
