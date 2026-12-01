#!/bin/sh
# Installs NotHoyo into NotProton, then offers to set up HoYoPlay in Steam.
#
#   install.sh                 install the plugin, then ask about the rest
#   install.sh --plugin-only   install the plugin and stop there
#   install.sh --yes           say yes to every question
#
# Run it again to update NotHoyo, or to put it back after NotProton reinstalls itself.

set -eu

release_zip="https://github.com/AliciaBurrito/NotHoyo/releases/latest/download/NotHoyo.zip"
# The patch, pinned to one release and checked before it's used.
patch_zip="${NOTHOYO_PATCH_ZIP:-https://github.com/AliciaBurrito/patch/releases/download/1.0/patch.zip}"
patch_sha256="${NOTHOYO_PATCH_SHA256:-64003c07c2944254700fe7eed5ed7ba584ed723c9ec5e372b3f6a879050a73dd}"
hoyoplay_setup="${NOTHOYO_HOYOPLAY_SETUP:-https://sg-public-api.hoyoverse.com/event/download_porter/trace/hyp_global/hyphoyoverse/default}"
# SteamGridDB artwork, full-res: cover (grid), background and wide cover (hero), logo.
cover="https://cdn2.steamgriddb.com/grid/a9fc8e69fb59a5e3edda06e56129b1e6.png"
hero="https://cdn2.steamgriddb.com/hero/21ad4f972f2471315fb7099e2ab30a53.png"
logo="https://cdn2.steamgriddb.com/logo/69857e4ffd74f3f24ee2966e851720bf.png"
hsr_cover="https://cdn2.steamgriddb.com/grid/14219e4acfc4c50d323a47c2a6994299.png"
hsr_hero="https://cdn2.steamgriddb.com/hero/6f61e7cf378ca73c9e07a049dbde7ba3.png"
hsr_logo="https://cdn2.steamgriddb.com/logo/804bfd285116c91c935176b2b199894d.png"
gi_cover="https://cdn2.steamgriddb.com/grid/128c4e5468edba9fb15b643d4c71dca2.png"
gi_hero="https://cdn2.steamgriddb.com/hero/226982ab9123047f22996f01ae642335.png"
gi_logo="https://cdn2.steamgriddb.com/logo/944eefd22dfe99fe7631b8ecc732c7cf.png"
zzz_cover="https://cdn2.steamgriddb.com/grid/0f3712da4b0a7219366accad1294c2b7.png"
zzz_hero="https://cdn2.steamgriddb.com/hero/912c3958f7545cc891334c5f671c7555.png"
zzz_logo="https://cdn2.steamgriddb.com/logo/6636876050dcade8ec8e3023b1afe9bc.png"

support="$HOME/Library/Application Support"
plugins="$support/notproton/plugins"
steam="$support/Steam"
name="HoYoPlay"

plugin_only=0
yes=0
for arg in "$@"; do
  case "$arg" in
    --plugin-only) plugin_only=1 ;;
    --yes) yes=1 ;;
    *) echo "usage: install.sh [--plugin-only] [--yes]" >&2; exit 2 ;;
  esac
done

say() { printf '%s\n' "$*"; }
die() { printf 'NotHoyo: %s\n' "$*" >&2; exit 1; }

# Ask on the terminal, since the script itself may be coming in on stdin. No terminal means no.
ask() {
  [ "$yes" = 1 ] && return 0
  { printf '%s [Y/n] ' "$1" > /dev/tty; } 2> /dev/null || return 1
  read -r answer < /dev/tty || answer=""
  case "$answer" in [nN]*) return 1 ;; esac
}

if [ -t 1 ]; then
  cat <<'BANNER'
    _   __      __  __  __
   / | / /___  / /_/ / / /___  __  ______
  /  |/ / __ \/ __/ /_/ / __ \/ / / / __ \
 / /|  / /_/ / /_/ __  / /_/ / /_/ / /_/ /
/_/ |_/\____/\__/_/ /_/\____/\__, /\____/
                             /____/

BANNER
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

[ "$(uname)" = Darwin ] || die "this is for macOS"
[ -d "$support/notproton" ] || die "NotProton isn't installed yet. Install it first, then run this again."

# The release next to this script, or the latest one from GitHub.
here=$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo .)
if [ -f "$here/plugins/nothoyo.conf" ]; then
  files=$here
else
  say "Downloading NotHoyo..."
  curl -fsSL "${NOTHOYO_ZIP:-$release_zip}" -o "$tmp/NotHoyo.zip" || die "couldn't download NotHoyo"
  ditto -x -k "$tmp/NotHoyo.zip" "$tmp/release"
  files="$tmp/release/NotHoyo"
  [ -f "$files/plugins/nothoyo.conf" ] || die "the download doesn't look like a NotHoyo release"
fi

# Built beside the old plugin and swapped in when complete. The conf goes last, so NotProton
# never sees it without its files.
mkdir -p "$plugins"
new="$plugins/nothoyo.new"
rm -rf "$new"
cp -R "$files/plugins/nothoyo" "$new"
if [ ! -d "$new/patch" ]; then
  old="$plugins/nothoyo/patch"
  if [ "$(cat "$old/release-sha256" 2>/dev/null || true)" = "$patch_sha256" ]; then
    cp -R "$old" "$new/patch"
  else
    say "Downloading the patch..."
    curl -fsSL "$patch_zip" -o "$tmp/patch.zip" || { rm -rf "$new"; die "couldn't download the patch"; }
    [ "$(shasum -a 256 "$tmp/patch.zip" | cut -d' ' -f1)" = "$patch_sha256" ] \
      || { rm -rf "$new"; die "the patch download isn't the expected file, so nothing was changed"; }
    ditto -x -k "$tmp/patch.zip" "$new/patch"
    printf '%s\n' "$patch_sha256" > "$new/patch/release-sha256"
  fi
fi
rm -rf "$plugins/nothoyo"
mv "$plugins/nothoyo.new" "$plugins/nothoyo"
cp "$files/plugins/nothoyo.conf" "$plugins/nothoyo.conf"
say "NotHoyo is installed."

hosts="$plugins/nothoyo/nothoyo-hosts"
if ! sh "$hosts" check; then
  say ""
  say "HoYoverse's games need a few analytics servers blocked before they'll start."
  say "This asks for your Mac's password once. You can also do it later, when the game first starts."
  if ask "Block them now?"; then
    sh "$hosts" block && say "Blocked." || say "Not blocked. The game will ask again when it starts."
  fi
fi

[ "$plugin_only" = 0 ] || exit 0

# --- Optional: HoYoPlay as a Steam shortcut -----------------------------------------------

helper="$files/nothoyo-steam"

# The Steam account that signed in last. Newer Steam leaves out MostRecent, so fall back to
# the newest sign-in.
user=$(awk '
  /^\t"[0-9]+"$/ { gsub(/[\t"]/, ""); id = $0 }
  /"MostRecent"[ \t]+"1"/ { recent = id }
  /"timestamp"/ { gsub(/[^0-9]/, "", $2); if ($2 + 0 > newest) { newest = $2 + 0; latest = id } }
  END { print (recent != "" ? recent : latest) }
' "$steam/config/loginusers.vdf" 2>/dev/null || true)
[ -n "$user" ] && user=$((user - 76561197960265728))
if [ -z "$user" ] || [ ! -d "$steam/userdata/$user" ]; then
  say "Couldn't find your Steam account, so HoYoPlay wasn't added to Steam."
  exit 0
fi
config="$steam/userdata/$user/config"

# When HoYoPlay is already a shortcut, skip its setup but still add shortcuts for any games
# installed since (add_game leaves existing ones alone).
have_hoyoplay=0
if "$helper" find-shortcut "$config/shortcuts.vdf" "$name" > /dev/null; then
  have_hoyoplay=1
  say "You already have a $name shortcut, so it's left as it is; checking for new games."
else
  say ""
  say "NotHoyo can also install HoYoPlay and add it to Steam, with NotHoyo turned on"
  say "and artwork in your library. Skip this if you'd rather set it up yourself."
  ask "Set up $name in Steam?" || exit 0
fi

# The NotProton tool to use: your Steam Play default if it's one, or else the newest one.
tools="$steam/compatibilitytools.d"
tool=$("$helper" default-tool "$steam/config/config.vdf" 2>/dev/null || true)
case "$tool" in
  notproton*) [ -x "$tools/$tool/run" ] || tool="" ;;
  *) tool="" ;;
esac
if [ -z "$tool" ]; then
  tool=$(ls -t "$tools" 2>/dev/null | grep '^notproton' | head -n 1 || true)
  [ -n "$tool" ] && [ -x "$tools/$tool/run" ] || die "NotProton's Steam Play tool isn't in $tools. Open NotProton once, then run this again."
fi

compatdata="$steam/steamapps/compatdata"
exe="$compatdata/APPID/pfx/drive_c/Program Files/HoYoPlay/launcher.exe"
appid=$("$helper" shortcut-id "$exe" "$name")
prefix="$compatdata/$appid"
exe="$prefix/pfx/drive_c/Program Files/HoYoPlay/launcher.exe"

# Same prefix every time, so an earlier setup's HoYoPlay may still be there.
if [ "$have_hoyoplay" = 1 ]; then
  : # already set up; the shortcut exists, just (re)check games below
elif [ -f "$exe" ]; then
  say ""
  say "HoYoPlay is already installed from an earlier setup, so that install is used."
  say "To install it fresh instead, delete this folder and run this again:"
  say "  $prefix"
else
  say ""
  say "Downloading HoYoPlay..."
  curl -fsSL "$hoyoplay_setup" -o "$tmp/HoYoPlaySetup.exe" || die "couldn't download HoYoPlay"
  say "Starting HoYoPlay's installer. Its window can take a minute or two to appear while"
  say "everything is set up, so leave this running."
  say "When it opens, keep its install location as it is and click Install. Once it's done,"
  say "HoYoPlay closes by itself. You'll start it from Steam from now on."
  mkdir -p "$prefix"
  (
    cd "$tmp"
    exec env STEAM_COMPAT_DATA_PATH="$prefix" \
      STEAM_COMPAT_CLIENT_INSTALL_PATH="$steam/Steam.AppBundle/Steam/Contents/MacOS" \
      STEAM_COMPAT_INSTALL_PATH="$tmp" STEAM_COMPAT_APP_ID=0 \
      "$tools/$tool/run" waitforexitandrun "$tmp/HoYoPlaySetup.exe" > /dev/null 2>&1
  ) &
  setup=$!
  # HoYoPlay opens by itself once installed. Stopping the run once it's up closes it.
  while kill -0 "$setup" 2> /dev/null; do
    if ls "$prefix"/pfx/drive_c/users/*/AppData/Roaming/Cognosphere/HYP/1_0/logs/launcher.log \
         > /dev/null 2>&1; then
      sleep 3
      kill "$setup" 2> /dev/null || true
      break
    fi
    sleep 1
  done
  wait "$setup" 2> /dev/null || true
  if [ ! -f "$exe" ]; then
    # Installed somewhere else: find HoYoPlay by its own HYP.exe.
    found=$(find "$prefix/pfx/drive_c" -maxdepth 6 -path '*/HYP.exe' 2>/dev/null | head -n 1 || true)
    [ -n "$found" ] && [ -f "$(dirname "$(dirname "$found")")/launcher.exe" ] \
      && exe="$(dirname "$(dirname "$found")")/launcher.exe" \
      || die "HoYoPlay didn't finish installing. Run this again to retry."
  fi
  say "HoYoPlay is installed."
fi

# Steam rewrites its shortcuts and settings when it quits, so it has to be closed for this.
was_running=0
if pgrep -x steam_osx > /dev/null; then
  was_running=1
  ask "Steam needs to close to add $name. Close it now?" || die "Steam is still open. Run this again when it's closed."
  osascript -e 'quit app "Steam"' > /dev/null 2>&1 || true
  i=0
  while pgrep -x steam_osx > /dev/null; do
    i=$((i + 1))
    [ "$i" -le 60 ] || die "Steam didn't close. Quit it yourself, then run this again."
    sleep 1
  done
fi

for f in "$config/shortcuts.vdf" "$steam/config/config.vdf"; do
  [ -f "$f" ] && cp "$f" "$f.before-nothoyo"
done
grid="$config/grid"
mkdir -p "$grid"

# Artwork from SteamGridDB into Steam's grid folder for one shortcut's appid. The wide cover is
# cut from the background; a download that fails just leaves Steam's default look.
install_art() {
  _id=$1 _cover=$2 _hero=$3 _logo=$4 _name=$5
  if curl -fsSL "$_cover" -o "$tmp/cover.png" && curl -fsSL "$_hero" -o "$tmp/hero.png" \
     && curl -fsSL "$_logo" -o "$tmp/logo.png"; then
    cp "$tmp/cover.png" "$grid/${_id}p.png"
    cp "$tmp/hero.png" "$grid/${_id}_hero.png"
    cp "$tmp/logo.png" "$grid/${_id}_logo.png"
    sips --resampleHeight 430 "$tmp/hero.png" --out "$tmp/wide.png" > /dev/null \
      && sips --cropToHeightWidth 430 920 "$tmp/wide.png" > /dev/null \
      && cp "$tmp/wide.png" "$grid/${_id}.png"
  else
    say "Couldn't download the artwork, so $_name has Steam's default look."
  fi
}

# A Steam shortcut running under NotProton, with its artwork and the tool set.
add_game() {
  _name=$1 _exe=$2 _opts=$3 _cover=$4 _hero=$5 _logo=$6
  if "$helper" find-shortcut "$config/shortcuts.vdf" "$_name" > /dev/null; then
    say "$_name is already in Steam, so it's left as it is."
    return 0
  fi
  _id=$("$helper" shortcut-id "$_exe" "$_name")
  "$helper" add-shortcut "$config/shortcuts.vdf" "$_id" "$_name" "$_exe" "$(dirname "$_exe")" \
    "$_opts" || die "couldn't add $_name to Steam"
  "$helper" set-tool "$steam/config/config.vdf" "$_id" "$tool" \
    || say "Couldn't set $_name to use $tool. Pick it under Properties > Compatibility in Steam."
  install_art "$_id" "$_cover" "$_hero" "$_logo" "$_name"
  say "$_name is in your Steam library, with NotHoyo turned on."
}

# HoYoPlay can't draw on Automatic in ARM64 prefixes. The overlay option only matters on ARM64,
# but stays set in case the prefix is switched. Every game shortcut carries the same two.
gfx="CX_GRAPHICS_BACKEND=dxmt NOTPROTON_FEX_OVERLAY=1"
add_game "$name" "$exe" "NOTPROTON_NOTHOYO=1 $gfx %command%" "$cover" "$hero" "$logo"

# One shortcut per installed game. Each runs in its own prefix, first in its session, while its
# files stay in HoYoPlay's. Star Rail goes through the patcher (the master row's launcher);
# Genshin and Zenless prepare the prefix with the protect hook and start with no launcher.
games="$(dirname "$exe")/games"
add_game_if() {
  _gexe="$games/$1/$2"
  [ -f "$_gexe" ] || return 0
  add_game "$3" "$_gexe" "$4=1 $gfx %command%" "$5" "$6" "$7"
}
add_game_if "Star Rail Games" StarRail.exe "Honkai: Star Rail" NOTPROTON_NOTHOYO \
  "$hsr_cover" "$hsr_hero" "$hsr_logo"
add_game_if "Genshin Impact game" GenshinImpact.exe "Genshin Impact" NOTPROTON_NOTHOYO_PROTECT \
  "$gi_cover" "$gi_hero" "$gi_logo"
add_game_if "ZenlessZoneZero Game" ZenlessZoneZero.exe "Zenless Zone Zero" NOTPROTON_NOTHOYO_PROTECT \
  "$zzz_cover" "$zzz_hero" "$zzz_logo"
[ "$was_running" = 0 ] || open -a Steam
