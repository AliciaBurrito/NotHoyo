#!/bin/sh
# Runs the fake HoYoPlay through nothoyo.exe in a throwaway prefix and prints both logs.
#
#   tests/run.sh <wine wrapper> <prefix>
#
# The wrapper is anything that runs "wrapper <prefix> <exe> [args]" with the right Wine env.
# It has to pass NOTHOYO_DRY_RUN through, or the fake game goes to the patcher for real.
# Never point this at a real game prefix.
set -eu

wine=$1
pfx=$2
here=$(cd "$(dirname "$0")/.." && pwd)

make -C "$here" -s
x86_64-w64-mingw32-gcc -O2 -municode -mwindows -o "$here/build/fake_hoyo.exe" "$here/tests/fake_hoyo.c" -lshell32 -ladvapi32

root="$pfx/drive_c/Program Files/FakeHoYoPlay"
rm -rf "$root"
mkdir -p "$root/1.0.0" "$root/games/Star Rail Games" "$root/games/ZenlessZoneZero Game" "$root/games/Honkai Impact 3rd Game" "$root/games/Petit Planet Game"
printf '[hyp]\nprimary_game=hkrpg_global\n' > "$root/config.ini"
printf '[General]\ngame_version=4.7.0\n' > "$root/games/Star Rail Games/config.ini"
cp "$here/build/fake_hoyo.exe" "$root/launcher.exe"
cp "$here/build/fake_hoyo.exe" "$root/1.0.0/HYP.exe"
cp "$here/build/fake_hoyo.exe" "$root/1.0.0/HYPWorker.exe"
cp "$here/build/fake_hoyo.exe" "$root/games/Star Rail Games/StarRail.exe"
cp "$here/build/fake_hoyo.exe" "$root/games/ZenlessZoneZero Game/ZenlessZoneZero.exe"
cp "$here/build/fake_hoyo.exe" "$root/games/Honkai Impact 3rd Game/BH3.exe"
cp "$here/build/fake_hoyo.exe" "$root/games/Petit Planet Game/PetitPlanet.exe"

# nothoyo.exe looks for the patcher next to itself, so give it an install dir like the real one.
inst="$pfx/drive_c/nothoyo-test"
rm -rf "$inst"
mkdir -p "$inst/patch"
cp "$here/build/nothoyo.exe" "$here/build/nothoyo_hook.dll" "$here/tools/nothoyo" "$inst/"
touch "$inst/patch/jadeite.exe" "$inst/patch/launcher_payload.dll" "$inst/patch/game_payload.dll"

rm -f "$pfx"/drive_c/users/*/AppData/Local/NotHoyo/*.log

# The fake HYP.exe loads the hook itself, by its Unix path like NotProton does, since NotProton
# isn't here to do it. The wrapper has to pass FAKE_HOYO_HOOK through too.
NOTHOYO_DRY_RUN=1 FAKE_HOYO_HOOK="\\\\?\\unix$inst/nothoyo_hook.dll" \
  "$wine" "$pfx" "$inst/nothoyo.exe" "$root/launcher.exe"

# Without the hook, nothoyo.exe should close HoYoPlay before it can start games.
NOTHOYO_DRY_RUN=1 "$wine" "$pfx" "$inst/nothoyo.exe" "$root/launcher.exe" || true

# What Steam's launch picker sends when Star Rail is picked on a HoYoPlay shortcut: the
# game should be handed to its own Steam shortcut, without HoYoPlay.
NOTHOYO_DRY_RUN=1 "$wine" "$pfx" "$inst/nothoyo.exe" "$root/launcher.exe" --nothoyo-game=hkrpg -picker-arg

# The user folder's name depends on how the prefix was made, and some are symlinks.
for logs in "$pfx"/drive_c/users/*/AppData/Local/NotHoyo; do
  [ -f "$logs/nothoyo.log" ] && break
done
echo "== nothoyo.log"
cat "$logs/nothoyo.log"
echo "== fake_hoyo.log"
cat "$logs/fake_hoyo.log"
