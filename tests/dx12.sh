#!/bin/sh
# Checks `nothoyo dx12`: Start Game's choice, Play in DX11, and HoYoPlay's own tick, in a made-up home.
set -u
suite=dx12
. "$(dirname "$0")/lib.sh"
helper=$(steam_helper)

mkdir -p "$work/bin"
cp "$root/tools/nothoyo" "$helper" "$work/bin/"
export HOME="$work/home"
nothoyo() { sh "$work/bin/nothoyo" "$@"; }
dir="$HOME/Library/Application Support/NotHoyo"

nothoyo dx12 on
check "Start Game's DX12" nothoyo dx12 get
check "goes with the launch it started" test ! -f "$dir/zzz-dx12-next"
check "and is remembered after" nothoyo dx12 get
nothoyo dx12 off
fails_ok "Start Game's DX11" nothoyo dx12 get

# A choice from long ago doesn't count for this launch.
echo on > "$dir/zzz-dx12"
echo off > "$dir/zzz-dx12-next"
touch -t 202001010000 "$dir/zzz-dx12-next"
check "an old choice is ignored" nothoyo dx12 get

nothoyo dx12 dx11
fails_ok "Play in DX11" nothoyo dx12 get
check "waits to untick the box" test -f "$dir/zzz-dx12-untick"
nothoyo dx12 on
same "the box still looks ticked, but means DX11" off "$(cat "$dir/zzz-dx12")"

# HoYoPlay's own tick, in a prefix that a HoYoPlay shortcut points at.
steam="$HOME/Library/Application Support/Steam"
pfx="$steam/steamapps/compatdata/3000000001/pfx"
db="$pfx/drive_c/users/me/AppData/Roaming/Cognosphere/HYP/1_0/fedata/Local Storage/leveldb"
python3 "$root/tests/leveldb.py" make "$db" '{"nap_global":{"userSelectedDX12":true}}'
mkdir -p "$steam/userdata/1/config" "$pfx/drive_c/HoYoPlay"
"$helper" add-shortcut "$steam/userdata/1/config/shortcuts.vdf" 3000000001 HoYoPlay \
  "$pfx/drive_c/HoYoPlay/launcher.exe" "$pfx/drive_c/HoYoPlay" "%command%"

if pgrep -f 'HYP\.exe' > /dev/null 2>&1; then
  echo "(HoYoPlay is running, so unticking isn't tested)"
else
  check "untick" sh -c 'sh "$1" dx12 untick "$2" > /dev/null' - "$work/bin/nothoyo" "$pfx"
  same "HoYoPlay's box is unticked" off "$("$helper" dx12-choice "$db")"
  check "and nothing is left waiting" test ! -f "$dir/zzz-dx12-untick"
fi

# With no fresh choice, HoYoPlay's box has the say over what was last picked.
echo on > "$dir/zzz-dx12"
rm -f "$dir/zzz-dx12-next" "$dir/zzz-dx12-untick"
"$helper" set-dx12-choice "$db" off
fails_ok "HoYoPlay's box over the last pick" nothoyo dx12 get
"$helper" set-dx12-choice "$db" on
check "either way" nothoyo dx12 get

# With China's HoYoPlay listed first, ZZZ still follows the box in its own HoYoPlay.
zzz="$pfx/drive_c/HoYoPlay/games/ZZZ/ZenlessZoneZero.exe"
mkdir -p "$(dirname "$zzz")" && touch "$zzz"
printf 'WINE REGISTRY Version 2\n\n[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\nap_global] 1\n"GameInstallPath"="C:\\\\HoYoPlay\\\\games\\\\ZZZ"\n' > "$pfx/user.reg"
cn="$steam/steamapps/compatdata/3000000002/pfx"
python3 "$root/tests/leveldb.py" make "$cn/drive_c/users/me/AppData/Roaming/miHoYo/HYP/1_1/fedata/Local Storage/leveldb" \
  '{"nap_cn":{"userSelectedDX12":true}}'
mkdir -p "$cn/drive_c/HoYoPlay"
vdf="$steam/userdata/1/config/shortcuts.vdf"
"$helper" remove-shortcut "$vdf" 3000000001
"$helper" add-shortcut "$vdf" 3000000002 "China" "$cn/drive_c/HoYoPlay/launcher.exe" "$cn/drive_c/HoYoPlay" "%command%"
"$helper" add-shortcut "$vdf" 3000000001 HoYoPlay "$pfx/drive_c/HoYoPlay/launcher.exe" "$pfx/drive_c/HoYoPlay" "%command%"
"$helper" set-dx12-choice "$db" off
fails_ok "ZZZ follows its own HoYoPlay's box" nothoyo dx12 get "$zzz"

finish
