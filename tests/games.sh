#!/bin/sh
# Checks each game's setup against tests/games.expected, and that nothoyo, games.c and nothoyo.conf
# agree on the games. --update rewrites games.expected after a deliberate change.

# The variables come from tools/nothoyo, loaded below, which shellcheck can't see from here.
# shellcheck disable=SC2154
set -u
suite=games
. "$(dirname "$0")/lib.sh"

# Loads the script's functions without running a command, as on macOS 27 with Rosetta 2, and with
# a home of our own for the runners.
export HOME="$work/home" NOTHOYO_MACOS=27.0 NOTHOYO_ROSETTA=1
sed '/^cmd=\$1$/,$d' "$root/tools/nothoyo" > "$work/nothoyo.sh"
# shellcheck source=/dev/null
. "$work/nothoyo.sh"

# A FEX tool and its Rosetta 2 twin, for game_tool. Build 1 has CrossArch and D3DMetal for ARM64.
lib() { echo "$runners/crossover-$1/CrossOver/lib/$2"; }
give() { mkdir -p "$(dirname "$(lib "$1" "$2")")" && touch "$(lib "$1" "$2")"; }
give 1 "$crossarch_dll"
give 1 "$d3dmetal_arm64_dll"
steam=$work/steam
for t in np-fex:fex np-ros:rosetta; do
  mkdir -p "$steam/compatibilitytools.d/${t%%:*}"
  echo "${t#*:}" > "$steam/compatibilitytools.d/${t%%:*}/flavor"
  echo 1 > "$steam/compatibilitytools.d/${t%%:*}/build"
done

# China's games, told apart by their config.ini.
cn="$work/cn"
mkdir -p "$cn"
printf '[General]\ncps=hyp_mihoyo\n' > "$cn/config.ini"

snapshot() {
  for x in $exes launcher.exe StarRail.exe:cn GenshinImpact.exe:cn ZenlessZoneZero.exe:cn \
           BH3.exe:cn PetitPlanet.exe:cn launcher.exe:cn; do
    case "$x" in
      (*:cn) x="${x%:cn}"; game "$cn/$x" || continue; echo "$x (China)" ;;
      (*) game "$x" || { echo "$x: no settings"; continue; }; echo "$x" ;;
    esac
    game_tool np-fex
    echo "  name     $name"
    echo "  row      $row"
    echo "  biz      $biz"
    echo "  options  $launch_options"
    echo "  tool     $pick_tool (HoYoPlay on np-fex)"
    echo "  art      $cover"
    echo "           $hero"
    echo "           $logo"
    [ -z "$wide" ] || echo "           $wide"
  done
}

if [ "${1-}" = --update ]; then
  snapshot > "$root/tests/games.expected"
  echo "==> games: wrote tests/games.expected"
  exit 0
fi
snapshot > "$work/got"
checks=$((checks + 1))
if ! diff -u "$root/tests/games.expected" "$work/got"; then
  echo "FAIL: game settings changed. If that's meant, run tests/games.sh --update."
  fails=$((fails + 1))
fi

# The conf as "row<tab>key<tab>value" lines.
awk '
  /^\[/ { row = substr($0, 2, length($0) - 2); next }
  /=/ && row != "" {
    key = $0; sub(/ *=.*/, "", key)
    value = $0; sub(/^[^=]*= */, "", value)
    print row "\t" key "\t" value
  }
' "$root/plugin/nothoyo.conf" > "$work/conf"
has() { grep -Fxq "$1	$2	$3" "$work/conf"; }
has_row() { grep -q "^$1	" "$work/conf"; }

# games.c's table as "exe biz name" lines.
sed -n 's/^ *{ GAME_[A-Z0-9]*, *L"\([^"]*\)", *L"\([^"]*\)", *L"\([^"]*\)".*/\2 \1 \3/p' \
  "$root/src/common/games.c" > "$work/c"
same "games.c has the script's games" "$exes" "$(cut -d' ' -f1 "$work/c" | tr '\n' ' ' | sed 's/ $//')"

for x in $exes; do
  game "$x"
  # China's Genshin has its own exe, and its Chinese name only in Steam.
  [ "$x" != YuanShen.exe ] || name=$(game GenshinImpact.exe && echo "$name")
  same "$x: games.c has the same short name and name" "$x $biz $name" "$(grep "^$x " "$work/c")"
  check "$x: the conf has $row" has_row "$row"
  check "$x: $row is for $x" has "$row" present "$x"
  check "$x: Steam's launch picker offers it" \
    has NOTPROTON_NOTHOYO_HOYOPLAY launch "$name = NotHoyo/installed/$biz = --nothoyo-game=$biz"
  cn_name=$(game "$cn/$x" && echo "$name")
  check "$x: China's launch picker offers it as $cn_name" \
    has NOTPROTON_NOTHOYO_HOYOPLAY launch "$cn_name = NotHoyo/installed/${biz}_cn = --nothoyo-game=$biz"
  check "$x: it can turn off updates" has NOTPROTON_NOTHOYO_NO_UPDATES present "$x"
  if [ -n "$video_fix" ]; then
    check "$x: it has the video playback fix" has_row "${row}_CUTSCENES"
  else
    fails_ok "$x: it has no video playback fix" has_row "${row}_CUTSCENES"
  fi
  # Star Rail's updates are nothoyo.exe's job. Every other game needs the hooks for them.
  if [ "$x" = StarRail.exe ]; then
    fails_ok "$x: no prelaunch" grep -q "^$row	prelaunch	" "$work/conf"
  else
    check "$x: prelaunch" grep -q "^$row	prelaunch	" "$work/conf"
    check "$x: postexit" grep -q "^$row	postexit	" "$work/conf"
  fi
done

check "the picker offers HoYoPlay" has NOTPROTON_NOTHOYO_HOYOPLAY launch "HoYoPlay = NotHoyo/installed/hoyoplay ="
check "and China's by its own name" has NOTPROTON_NOTHOYO_HOYOPLAY launch "米哈游启动器 = NotHoyo/installed/hoyoplay_cn ="

# The installer adds HoYoPlay's shortcut itself, before the script takes over.
game launcher.exe
same "the installer gives HoYoPlay the script's launch options" "\"$launch_options\"" \
  "$(grep -o '"NOTPROTON_NOTHOYO_HOYOPLAY=1[^"]*"' "$root/nothoyo.sh")"

# Each game's tool, emulator and backend, as "tool emulator backend", from game_tool.
picked() { game "$1" && game_tool np-fex && echo "$pick_tool ${emu:--} $backend"; }
d="$steam/compatibilitytools.d"
same "CrossArch first" "np-fex crossarch dxmt" "$(picked GenshinImpact.exe)"
same "ZZZ too, on D3DMetal" "np-fex crossarch d3dmetal" "$(picked ZenlessZoneZero.exe)"
same "HoYoPlay too, on DXMT" "np-fex crossarch dxmt" "$(picked launcher.exe)"
same "Rosetta 2 before macOS 27" "np-ros - dxmt" "$(NOTHOYO_MACOS=26.4 picked BH3.exe)"
same "and for ZZZ" "np-ros - d3dmetal" "$(NOTHOYO_MACOS=26.4 picked ZenlessZoneZero.exe)"
rm "$(lib 1 "$d3dmetal_arm64_dll")"
same "ZZZ goes to Rosetta 2 when CrossArch has no D3DMetal" "np-ros - d3dmetal" "$(picked ZenlessZoneZero.exe)"
same "while the rest stay on CrossArch" "np-fex crossarch dxmt" "$(picked StarRail.exe)"
same "FEX last, on DXMT" "np-fex fex dxmt" "$(NOTHOYO_MACOS=26.4 NOTHOYO_ROSETTA=0 picked PetitPlanet.exe)"
same "HoYoPlay as well" "np-fex fex dxmt" "$(NOTHOYO_MACOS=26.4 NOTHOYO_ROSETTA=0 picked launcher.exe)"
same "and ZZZ too without D3DMetal for ARM64" "np-fex fex dxmt" \
  "$(NOTHOYO_MACOS=26.4 NOTHOYO_ROSETTA=0 picked ZenlessZoneZero.exe)"
give 1 "$d3dmetal_arm64_dll"
same "or on D3DMetal with it" "np-fex fex d3dmetal" "$(NOTHOYO_MACOS=26.4 NOTHOYO_ROSETTA=0 picked ZenlessZoneZero.exe)"
NOTHOYO_ROSETTA=0 NOTHOYO_MACOS=26.4
game ZenlessZoneZero.exe && game_tool np-fex
NOTHOYO_ROSETTA=1 NOTHOYO_MACOS=27.0
check "the emulator goes in the launch options" sh -c 'case " $1 " in (*" CX_X86_EMULATOR=fex "*) ;; (*) exit 1 ;; esac' - "$game_gfx"
check "with the overlay option" sh -c 'case " $1 " in (*" NOTPROTON_FEX_OVERLAY=1 "*) ;; (*) exit 1 ;; esac' - "$game_gfx"
game launcher.exe
fails_ok "but not for HoYoPlay" sh -c 'case " $1 " in (*" NOTPROTON_FEX_OVERLAY="*) ;; (*) exit 1 ;; esac' - "$game_gfx"

# A shortcut that already has a prefix sticks to its architecture, or NotProton would ask for a rebuild.
picked_on() { game "$1" && game_tool np-fex "$2" && echo "$pick_tool ${emu:--} $backend"; }
same "an x86 prefix stays on Rosetta 2" "np-ros - dxmt" "$(picked_on GenshinImpact.exe 8664)"
same "an ARM64 one stays on CrossArch" "np-fex crossarch dxmt" "$(picked_on GenshinImpact.exe aa64)"
same "or goes to FEX before macOS 27" "np-fex fex dxmt" "$(NOTHOYO_MACOS=26.4 picked_on GenshinImpact.exe aa64)"
same "an x86 prefix goes to CrossArch if Rosetta 2 isn't installed" "np-fex crossarch dxmt" \
  "$(NOTHOYO_ROSETTA=0 picked_on GenshinImpact.exe 8664)"

# The architecture is read from the prefix's ntdll.
ntdll() {
  f="$steam/steamapps/compatdata/$1/pfx/drive_c/windows/system32/ntdll.dll"
  mkdir -p "$(dirname "$f")"
  printf 'MZ' > "$f"
  head -c 58 /dev/zero >> "$f"
  printf '\100\000\000\000PE\000\000'"$2" >> "$f"
}
ntdll 3100000001 '\144\252'
ntdll 3100000002 '\144\206'
ntdll 3100000003 '\114\001'
same "an ARM64 prefix" aa64 "$(prefix_arch 3100000001)"
same "an x86-64 one" 8664 "$(prefix_arch 3100000002)"
same "a 32-bit x86 one counts as x86" 8664 "$(prefix_arch 3100000003)"
same "and nothing when there's no prefix" "" "$(prefix_arch 3100000004)"
# A newer build wins, unless the player's default is another one that qualifies.
for t2 in np-fex2:fex np-ros2:rosetta; do
  mkdir -p "$d/${t2%%:*}"
  echo "${t2#*:}" > "$d/${t2%%:*}/flavor"
  echo 2 > "$d/${t2%%:*}/build"
done
give 2 "$crossarch_dll"
same "the newest build with CrossArch" "np-fex2 crossarch dxmt" "$(picked StarRail.exe)"
same "or its Rosetta 2 tool" "np-ros2 - dxmt" "$(NOTHOYO_MACOS=26.4 picked StarRail.exe)"
same "the player's default's build first" "np-fex crossarch dxmt" "$(steam_default=np-ros picked StarRail.exe)"
same "and its Rosetta 2 tool" "np-ros - dxmt" "$(steam_default=np-fex NOTHOYO_MACOS=26.4 picked StarRail.exe)"
same "a kind of tool NotProton doesn't make today isn't picked" "np-fex2 crossarch dxmt" \
  "$(mkdir -p "$d/np-new" && echo arm64 > "$d/np-new/flavor" && echo 9 > "$d/np-new/build" && picked StarRail.exe)"
rm -rf "$d/np-fex2" "$d/np-ros2" "$d/np-new"

finish
