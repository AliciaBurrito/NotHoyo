#!/bin/sh
# Runs the fake HoYoPlay through nothoyo.exe and the hook in a throwaway prefix, and checks their logs.
# The Wine wrapper (tests/wine.sh by default) has to keep the environment. Never use a real prefix.
set -u
suite=wine
. "$(dirname "$0")/lib.sh"

wine=${1:-$root/tests/wine.sh}
pfx=${2:-$root/build/test-prefix}
mkdir -p "$pfx"
pfx=$(cd "$pfx" && pwd -P)

make -C "$root" -s check-tools build/nothoyo.exe build/nothoyo_hook.dll || exit 1
mingw="x86_64-w64-mingw32-gcc -O2 -municode -DUNICODE -D_UNICODE -I$root/src/common"
$mingw -mwindows -o "$root/build/fake_hoyo.exe" "$root/tests/fake_hoyo.c" -lshell32 -ladvapi32 || exit 1
echo 'int hylauncher;' | x86_64-w64-mingw32-gcc -shared -x c -o "$root/build/HYLauncher.dll" - || exit 1
$mingw -I"$root/src/launcher" -o "$root/build/unit.exe" "$root/tests/unit.c" "$root/src/launcher/fps.c" "$root"/src/common/*.c \
  -ladvapi32 || exit 1

echo "== unit"
check "the shared helpers" "$wine" "$pfx" "$root/build/unit.exe"

hyp="$pfx/drive_c/Program Files/FakeHoYoPlay"
rm -rf "$hyp"
mkdir -p "$hyp/1.0.0" "$hyp/games/Star Rail Games" "$hyp/games/Genshin Impact Game" \
  "$hyp/games/YuanShen Game" "$hyp/games/ZenlessZoneZero Game" "$hyp/games/Honkai Impact 3rd Game" \
  "$hyp/games/Petit Planet Game"
printf '[hyp]\nprimary_game=hkrpg_global\n' > "$hyp/config.ini"
printf '[General]\ngame_version=4.7.0\n' > "$hyp/games/Star Rail Games/config.ini"
for f in launcher.exe 1.0.0/HYP.exe 1.0.0/HYPWorker.exe "games/Star Rail Games/StarRail.exe" \
         "games/Genshin Impact Game/GenshinImpact.exe" "games/YuanShen Game/YuanShen.exe" \
         "games/ZenlessZoneZero Game/ZenlessZoneZero.exe" "games/Honkai Impact 3rd Game/BH3.exe" \
         "games/Petit Planet Game/PetitPlanet.exe"; do
  cp "$root/build/fake_hoyo.exe" "$hyp/$f"
done
cp "$root/build/HYLauncher.dll" "$hyp/1.0.0/"

# nothoyo.exe looks for the patcher next to itself, so give it an install folder like the real one.
inst="$pfx/drive_c/nothoyo-test"
rm -rf "$inst"
mkdir -p "$inst/patch"
cp "$root/build/nothoyo.exe" "$root/build/nothoyo_hook.dll" "$root/tools/nothoyo" "$inst/"
touch "$inst/patch/jadeite.exe" "$inst/patch/launcher_payload.dll" "$inst/patch/game_payload.dll"
rm -f "$pfx"/drive_c/users/*/AppData/Local/NotHoyo/*.log

export NOTHOYO_DRY_RUN=1

# The fake HYP.exe loads the hook itself, by its Unix path like NotProton does, since NotProton
# isn't here to do it.
echo "== HoYoPlay with the hook"
FAKE_HOYO_HOOK="\\\\?\\unix$inst/nothoyo_hook.dll" "$wine" "$pfx" "$inst/nothoyo.exe" "$hyp/launcher.exe"

# Without the hook, nothoyo.exe should close HoYoPlay before it can start games.
echo "== HoYoPlay without the hook"
"$wine" "$pfx" "$inst/nothoyo.exe" "$hyp/launcher.exe"

# What Steam's launch picker sends when Star Rail is picked on a HoYoPlay shortcut: the game
# should be handed to its own Steam shortcut, without HoYoPlay.
echo "== the launch picker"
"$wine" "$pfx" "$inst/nothoyo.exe" "$hyp/launcher.exe" --nothoyo-game=hkrpg -picker-arg

# Play without Mods on ZZZ puts --nothoyo-no-mods after the game, which the game mustn't get.
echo "== Play without Mods"
NOTPROTON_NOTHOYO_ZENLESS_XXMI=1 "$wine" "$pfx" "$inst/nothoyo.exe" "$hyp/games/ZenlessZoneZero Game/ZenlessZoneZero.exe" \
  --nothoyo-no-mods -zzz-arg

# The user folder's name depends on how the prefix was made, and some are symlinks.
for logs in "$pfx"/drive_c/users/*/AppData/Local/NotHoyo; do
  [ -f "$logs/nothoyo.log" ] && break
done
log="$logs/nothoyo.log"
fake="$logs/fake_hoyo.log"
[ -f "$log" ] || { echo "FAIL: nothoyo.exe didn't run, as there's no log"; exit 1; }
has() { grep -Fq "$2" "$1"; }
count() { grep -Fc "$2" "$1"; }
handed() { echo "would have handed C:\\Program Files\\FakeHoYoPlay\\games\\$1 to Steam"; }

check "the hook loads into HoYoPlay" has "$log" "the hook is in HoYoPlay"
check "HoYoPlay is told about the GPU" has "$log" "telling HoYoPlay its GPU is NVIDIA GeForce RTX 4090"
check "the DX12 check is answered" has "$log" "answered HoYoPlay's DX12 check"
check "HoYoPlay's worker says DX12 works" has "$fake" '"name":"NVIDIA GeForce RTX 4090"'
same "Star Rail goes to Steam, each way HoYoPlay starts it, and from the picker" 4 \
  "$(count "$log" "$(handed 'Star Rail Games\StarRail.exe')")"
check "Genshin goes to Steam" has "$log" "$(handed 'Genshin Impact Game\GenshinImpact.exe')"
check "and its CN version" has "$log" "$(handed 'YuanShen Game\YuanShen.exe')"
check "ZZZ with DX12 ticked" has "$log" "dry run, DX12 on"
check "and unticked" has "$log" "dry run, DX12 off"
same "ZZZ goes to Steam both times" 2 "$(count "$log" "$(handed 'ZenlessZoneZero Game\ZenlessZoneZero.exe')")"
check "HI3 goes to Steam" has "$log" "$(handed 'Honkai Impact 3rd Game\BH3.exe')"
check "Petit Planet goes to Steam" has "$log" "$(handed 'Petit Planet Game\PetitPlanet.exe')"
check "HoYoPlay without the hook is closed" has "$log" "refusing to launch: HoYoPlay started without NotHoyo's hook"
check "the hook is in HoYoPlay the first time" has "$fake" "hook is loaded"
check "and not the second" has "$fake" "hook isn't loaded"

# The block's build for the tests adds a .test name and says when it answers, since something else
# on this Mac may already block the real ones. Wine loads it the way NotProton's Rosetta runners do.
echo "== the analytics block"
x86_64-w64-mingw32-gcc -O2 -o "$work/wlookup.exe" "$root/tests/block/wlookup.c" -lws2_32 -ldnsapi || exit 1
clang -O1 -arch arm64 -arch x86_64 -dynamiclib -fvisibility=hidden -lresolv -DBLOCK_TEST_HOST='"blocked.nothoyo.test"' \
  -o "$work/block.dylib" "$root/src/block/nothoyo-block.c" "$root/src/block/timeout.c" || exit 1
blocked() { NOTHOYO_INSERT="$work/block.dylib" "$wine" "$pfx" "$work/wlookup.exe" "$@" 2> "$work/block.err" | tr -d '\r'; }
same "a game's lookup gets both kinds of address" "0.0.0.0:443 [::]:443" "$(blocked getaddrinfo blocked.nothoyo.test)"
same "an old-style one gets 0.0.0.0" "0.0.0.0" "$(blocked gethostbyname blocked.nothoyo.test)"
same "so does one from a process the game starts" "0.0.0.0:443 [::]:443" "$(blocked child getaddrinfo blocked.nothoyo.test)"
# Without the block this would ask a real DNS server, so it only runs once the block is in.
if grep -q "answered blocked.nothoyo.test" "$work/block.err"; then
  same "Windows' DNS API finds no such name" "error 9003" "$(blocked dns blocked.nothoyo.test)"
  check "and the block is what said so" grep -q "answered blocked.nothoyo.test" "$work/block.err"
fi
# Sorted, as the Mac's resolver can give the two addresses either way round.
same "other names are looked up as usual" "127.0.0.1:443 [::1]:443" \
  "$(blocked getaddrinfo localhost | tr ' ' '\n' | LC_ALL=C sort | xargs)"

if [ "$fails" -ne 0 ]; then
  echo "== nothoyo.log"
  cat "$log"
  echo "== fake_hoyo.log"
  cat "$fake"
fi
zzz_args=$(grep -F "game ZenlessZoneZero.exe running, args:" "$fake" | tail -1)
check "ZZZ gets its own arguments after Play without Mods" sh -c 'case "$1" in *-zzz-arg*) ;; *) exit 1 ;; esac' - "$zzz_args"
check "but not the picker's marker" sh -c 'case "$1" in *--nothoyo-no-mods*) exit 1 ;; esac' - "$zzz_args"

finish
