#!/bin/sh
# Checks each game's setup against tests/games.expected, and that nothoyo, games.c and nothoyo.conf
# agree on the games. --update rewrites games.expected after a deliberate change.
set -u
suite=games
. "$(dirname "$0")/lib.sh"

# The script's functions, without running a command.
sed '/^cmd=\$1$/,$d' "$root/tools/nothoyo" > "$work/nothoyo.sh"
. "$work/nothoyo.sh"

# A FEX tool and its Rosetta 2 twin, for game_tool.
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
    echo "  name     $name"
    echo "  row      $row"
    echo "  biz      $biz"
    echo "  options  $on $game_gfx %command%"
    echo "  tool     $(game_tool np-fex) (HoYoPlay on np-fex)"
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
same "the installer gives HoYoPlay the script's launch options" "\"$on $game_gfx %command%\"" \
  "$(grep -o '"NOTPROTON_NOTHOYO_HOYOPLAY=1[^"]*"' "$root/nothoyo.sh")"

# A tool of a kind NotProton doesn't make today still goes to its build's Rosetta 2 twin, and
# a FEX tool without one is kept, with a warning.
d="$steam/compatibilitytools.d"
mkdir -p "$d/np-new" "$d/np-lone"
echo arm64 > "$d/np-new/flavor"
echo 1 > "$d/np-new/build"
echo fex > "$d/np-lone/flavor"
echo 9 > "$d/np-lone/build"
game BH3.exe
same "a new kind of tool goes to its Rosetta 2 twin" np-ros "$(game_tool np-new)"
same "a FEX tool without a twin is kept" np-lone "$(game_tool np-lone 2> /dev/null)"
check "with a warning" sh -c '[ -n "$1" ]' - "$(game_tool np-lone 2>&1 > /dev/null)"
same "a Rosetta 2 tool stays" np-ros "$(game_tool np-ros)"

finish
