#!/bin/sh
# Checks nothoyo.sh against a made-up home with NotProton and Steam, using this build's release files
# and a stand-in patch, so nothing is downloaded and nothing real changes.
set -u
suite=install
. "$(dirname "$0")/lib.sh"

needs_full_build
# A fresh build downloads GStreamer's pinned headers, which the network guard would refuse.
NOTHOYO_TEST_NETWORK=1 make -C "$root" -s dist > /dev/null || exit 1
release="$root/build/dist/NotHoyo"

# A home with NotProton.
home="$work/home"
support="$home/Library/Application Support"
plugins="$support/notproton/plugins"
mkdir -p "$support/notproton" "$home/Desktop" "$work/fakebin"
export NOTHOYO_NO_ART=1 NOTHOYO_MACOS=27.0 NOTHOYO_ROSETTA=1
# Finder isn't opened for --logs.
printf '#!/bin/sh\n' > "$work/fakebin/open"
chmod +x "$work/fakebin/open"

# The patch, as a zip like the real one.
mkdir -p "$work/patch"
for f in jadeite.exe launcher_payload.dll game_payload.dll LICENSE.txt; do echo "$f" > "$work/patch/$f"; done
(cd "$work/patch" && ditto -c -k --norsrc --noextattr . "$work/patch.zip")
sha=$(shasum -a 256 "$work/patch.zip" | cut -d' ' -f1)

installer() {
  HOME="$home" PATH="$work/fakebin:$PATH" NOTHOYO_PATCH_ZIP="file://$work/patch.zip" \
    NOTHOYO_PATCH_SHA256="$sha" sh "$release/nothoyo.sh" "$@" < /dev/null > "$work/out" 2>&1
}

echo 1.2.0 > "$support/notproton/dylib.version"
fails_ok "an older NotProton is turned away" installer --plugin-only
check "saying why" grep -q "needs NotProton 1.3.2 or newer" "$work/out"
check "before anything is installed" test ! -e "$plugins/nothoyo"
echo 1.3.1 > "$support/notproton/dylib.version"
fails_ok "and so is one a patch release short" installer --plugin-only
for v in 1.4 1.4.0 2.0.0; do
  echo "$v" > "$support/notproton/dylib.version"
  check "but $v is new enough" installer --plugin-only
done
rm -rf "${plugins:?}/nothoyo" "${plugins:?}/nothoyo.conf" "${plugins:?}/translations/nothoyo"

echo 1.3.2 > "$support/notproton/dylib.version"
check "install the plugin" installer --plugin-only
check "saying which version" grep -qx "NotHoyo $(cat "$root/VERSION") has been installed." "$work/out"
check "the conf is there" cmp -s "$plugins/nothoyo.conf" "$root/plugin/nothoyo.conf"
check "with its Chinese translation" cmp -s "$plugins/translations/nothoyo/zh-Hans.lang" "$root/plugin/translations/nothoyo/zh-Hans.lang"
check "the script is there" cmp -s "$plugins/nothoyo/nothoyo" "$root/tools/nothoyo"
check "the patch is there" cmp -s "$plugins/nothoyo/patch/jadeite.exe" "$work/patch/jadeite.exe"
same "with its version noted for About" "$(sed -n 's/^patch_version=//p' "$root/nothoyo.sh")" \
  "$(cat "$plugins/nothoyo/patch/version" 2> /dev/null)"
same "and which release it came from" "$sha" "$(cat "$plugins/nothoyo/patch/release-sha256")"

# The double-click launcher, run without a terminal as a test can't answer one.
check "the release has a double-click launcher" test -x "$release/Install-NotHoyo.command"
mkdir -p "$work/unzipped" && ditto -x -k "$root/build/dist/NotHoyo.zip" "$work/unzipped"
check "still executable from the zip" test -x "$work/unzipped/NotHoyo/Install-NotHoyo.command"
HOME="$home" PATH="$work/fakebin:$PATH" NOTHOYO_PATCH_ZIP="file://$work/nowhere.zip" NOTHOYO_PATCH_SHA256="$sha" \
  /usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' sh "$release/Install-NotHoyo.command" \
  < /dev/null > "$work/out" 2>&1
check "which runs nothoyo.sh from its own folder" grep -q "has been reinstalled" "$work/out"
check "and waits to be closed" grep -q "Press Return to finish" "$work/out"

# An update keeps the patch it has, so it doesn't download it again.
echo stale > "$plugins/nothoyo/stale-file"
echo stale > "$plugins/translations/nothoyo/xx.lang"
# Like an install from before the version was saved.
rm "$plugins/nothoyo/patch/version"
mkdir -p "$plugins/translations/other" && echo other > "$plugins/translations/other/it.lang"
HOME="$home" NOTHOYO_PATCH_ZIP="file://$work/nowhere.zip" NOTHOYO_PATCH_SHA256="$sha" \
  sh "$release/nothoyo.sh" --plugin-only < /dev/null > "$work/out" 2>&1
check "the same version again" grep -qx "NotHoyo $(cat "$root/VERSION") has been reinstalled." "$work/out"
check "the installer keeps a log of what it said" \
  grep -qx "NotHoyo $(cat "$root/VERSION") has been reinstalled." "$home/Library/Logs/NotHoyo/nothoyo-install.log"
check "and how it ended" grep -qx "=== exit 0" "$home/Library/Logs/NotHoyo/nothoyo-install.log"
check "keeps the patch without downloading it" cmp -s "$plugins/nothoyo/patch/jadeite.exe" "$work/patch/jadeite.exe"
check "and notes its version" test -s "$plugins/nothoyo/patch/version"
check "and replaces the old files" test ! -e "$plugins/nothoyo/stale-file"

# An update runs the release's nothoyo.sh on its own, with the zip it checked.
mkdir -p "$work/alone"
cp "$release/nothoyo.sh" "$work/alone/"
HOME="$home" PATH="$work/fakebin:$PATH" NOTHOYO_ZIP="file://$root/build/dist/NotHoyo.zip" \
  NOTHOYO_PATCH_ZIP="file://$work/patch.zip" NOTHOYO_PATCH_SHA256="$sha" sh "$work/alone/nothoyo.sh" --plugin-only < /dev/null > "$work/out" 2>&1
check "a lone installer installs from the zip it's given" grep -qx "NotHoyo $(cat "$root/VERSION") has been reinstalled." "$work/out"
check "and says it's downloading it" grep -qx "Downloading NotHoyo..." "$work/out"

# A patch file that's gone or damaged is downloaded again, rather than copied as it is.
rm "$plugins/nothoyo/patch/game_payload.dll"
# Only a local file can stand in for the patch. This curl notes the web address it's asked for and fails.
mkdir -p "$work/netbin"
printf '#!/bin/sh\nfor a; do case "$a" in (http*) echo "$a" >> "%s" ;; esac; done\nexit 22\n' "$work/asked" \
  > "$work/netbin/curl"
chmod +x "$work/netbin/curl"
HOME="$home" PATH="$work/netbin:$work/fakebin:$PATH" NOTHOYO_PATCH_ZIP=https://example.invalid/patch.zip \
  NOTHOYO_PATCH_SHA256="$sha" sh "$release/nothoyo.sh" --plugin-only < /dev/null > "$work/out" 2>&1
same "a web address can't stand in for the patch" \
  "$(sed -n 's/^patch_zip=//p' "$root/nothoyo.sh")" "$(cat "$work/asked" 2> /dev/null)"
installer --plugin-only
check "a missing patch file comes back" cmp -s "$plugins/nothoyo/patch/game_payload.dll" "$work/patch/game_payload.dll"
echo damaged > "$plugins/nothoyo/patch/jadeite.exe"
installer --plugin-only
check "and so does a damaged one" cmp -s "$plugins/nothoyo/patch/jadeite.exe" "$work/patch/jadeite.exe"
echo 0.0.1 > "$plugins/nothoyo/VERSION"
check "an update" installer --plugin-only
check "says which version it came from" grep -qx "NotHoyo has been updated from 0.0.1 to $(cat "$root/VERSION")." "$work/out"
check "and drops a translation it no longer has" test ! -e "$plugins/translations/nothoyo/xx.lang"
echo 99.0.0 > "$plugins/nothoyo/VERSION"
fails_ok "an older release isn't installed without asking" installer --plugin-only
check "saying so" grep -qx "Nothing was changed, so NotHoyo 99.0.0 is still installed." "$work/out"
same "and keeping the newer one" 99.0.0 "$(cat "$plugins/nothoyo/VERSION")"
echo 0.0.1 > "$plugins/nothoyo/VERSION"
installer --plugin-only
check "but not another plugin's" test -f "$plugins/translations/other/it.lang"
same "leaving nothing half done" "nothoyo nothoyo.conf translations" "$(ls "$plugins" | tr '\n' ' ' | sed 's/ $//')"

# A patch that isn't the expected file is refused, and the install stays as it was.
echo other > "$plugins/nothoyo/patch/release-sha256"
HOME="$home" NOTHOYO_PATCH_ZIP="file://$work/patch.zip" NOTHOYO_PATCH_SHA256=0000 \
  sh "$release/nothoyo.sh" --plugin-only < /dev/null > "$work/out" 2>&1
check "a wrong patch is refused" grep -q "isn't the expected file" "$work/out"
check "and the install is kept" test -f "$plugins/nothoyo/nothoyo"
same "with nothing left over" "nothoyo nothoyo.conf translations" "$(ls "$plugins" | tr '\n' ' ' | sed 's/ $//')"
echo "$sha" > "$plugins/nothoyo/patch/release-sha256"

# A HoYoPlay shortcut the player renamed is still found, so no second one gets added.
steam="$support/Steam"
user=12345
config="$steam/userdata/$user/config"
mkdir -p "$config" "$steam/config" "$steam/compatibilitytools.d/notproton-fex-1"
printf '"users"\n{\n\t"%s"\n\t{\n\t\t"MostRecent"\t\t"1"\n\t}\n}\n' $((steam_id_base + user)) \
  > "$steam/config/loginusers.vdf"
printf '"InstallConfigStore"\n{\n\t"CompatToolMapping"\n\t{\n\t}\n}\n' > "$steam/config/config.vdf"
printf '"UserLocalConfigStore"\n{\n}\n' > "$config/localconfig.vdf"
printf '#!/bin/sh\n' > "$steam/compatibilitytools.d/notproton-fex-1/run"
chmod +x "$steam/compatibilitytools.d/notproton-fex-1/run"
hyp="$steam/steamapps/compatdata/3000000001/pfx/drive_c/Program Files/HoYoPlay"
mkdir -p "$hyp"
touch "$hyp/launcher.exe"
"$root/build/nothoyo-steam" add-shortcut "$config/shortcuts.vdf" 3000000001 "My HoYoverse" \
  "$hyp/launcher.exe" "$hyp" "NOTPROTON_NOTHOYO_HOYOPLAY=1 %command%"
cp "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"
check "set up with a renamed HoYoPlay shortcut" installer --yes
check "finds it" grep -q "You already have a HoYoPlay shortcut" "$work/out"
check "and leaves Steam's shortcuts alone" cmp -s "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"

# With no options once everything is set up, a menu of what --help lists.
menu() { answer=$1; shift; NOTHOYO_MENU_ANSWER=$answer installer "$@"; }
check "the menu's Quit" menu 8
check "shows the menu" grep -qx "NotHoyo and HoYoPlay are already set up." "$work/out"
check "with a blank line above and below the list" sh -c \
  'grep -A1 "What would you like to do" "$1" | tail -n 1 | grep -qx "" && grep -A1 "^  8  Quit" "$1" | tail -n 1 | grep -qx ""' - "$work/out"
check "offering China's HoYoPlay" grep -q "^  3  Install HoYoPlay for mainland China" "$work/out"
check "but not the global one it has" sh -c '! grep -q "Install the global HoYoPlay" "$1"' - "$work/out"
check "and quits without installing" sh -c '! grep -Eq "has been installed|has been reinstalled|has been updated" "$1"' - "$work/out"
check "the menu's prefixes" menu 5
check "goes straight there" sh -c '! grep -Eq "has been installed|has been reinstalled|has been updated" "$1"' - "$work/out"
check "the menu's update" menu 1
check "updates" grep -q "You already have a HoYoPlay shortcut" "$work/out"
fails_ok "a choice it doesn't have" menu 9
check "--global with the global HoYoPlay" menu 8 --global
check "shows the menu too" grep -q "NotHoyo and HoYoPlay are already set up" "$work/out"
menu 8 --cn
check "but not first with --cn and no China's" sh -c '! grep -q "already set up" "$1"' - "$work/out"
check "only after offering to install it" grep -qx "What would you like to do?" "$work/out"
check "and leaves Steam's shortcuts alone" cmp -s "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"
check "the menu's repair" menu 4
check "resets the shortcuts" grep -q "back to NotHoyo's defaults" "$work/out"
cp "$work/shortcuts-before.vdf" "$config/shortcuts.vdf"

# Each number answers one menu, so running out of them means it didn't come back again.
menus() { grep -c "^  8  Quit" "$work/out"; }
check "the menu comes back after each job" menu "5 1 6 8"
same "once per job" 4 "$(menus)"
same "naming what's set up only the first time" 1 "$(grep -c "are already set up" "$work/out")"
check "always below a blank line" sh -c \
  '! grep -B1 "^What would you like to do?" "$1" | grep -v "^What would\|^--\|already set up" | grep -q .' - "$work/out"
check "never with two blank lines in a row" sh -c 'cat -s "$1" | cmp -s - "$1"' - "$work/out"
mv "$steam/compatibilitytools.d" "$work/tools-aside"
check "and after one that fails" menu "3 8"
check "which says why" grep -q "Steam Play tool couldn't be found" "$work/out"
same "and shows the menu again" 2 "$(menus)"
mv "$work/tools-aside" "$steam/compatibilitytools.d"
# In a real terminal, with Return pressed once too often while the installer is busy.
cat > "$work/keys.exp" <<'EOF2'
set timeout 30
spawn -noecho sh [lindex $argv 0]
expect "Choose 1-8"
send "6\r\r"
expect "Choose 1-8"
expect -timeout 2 "Choose 1-8"
send "8\r"
expect eof
EOF2
HOME="$home" PATH="$work/fakebin:$PATH" NOTHOYO_PATCH_ZIP="file://$work/patch.zip" NOTHOYO_PATCH_SHA256="$sha" \
  /usr/bin/expect "$work/keys.exp" "$release/nothoyo.sh" 2>&1 | tr -d '\r' > "$work/out"
same "a Return pressed early doesn't answer the menu" 2 "$(menus)"
check "so nothing gets updated" sh -c '! grep -q "has been reinstalled" "$1"' - "$work/out"
installer --prefixes
check "but not after an option" sh -c '! grep -q "What would you like to do" "$1"' - "$work/out"
# With a game XXMI works with, the installer downloads it quietly. There's no release to find here.
mkdir -p "$hyp/games/Genshin Impact game"
touch "$hyp/games/Genshin Impact game/GenshinImpact.exe"
"$root/build/nothoyo-steam" add-shortcut "$config/shortcuts.vdf" 3000000003 "Genshin Impact" \
  "$hyp/games/Genshin Impact game/GenshinImpact.exe" "$hyp" "NOTPROTON_NOTHOYO_GENSHIN=1 %command%"
(NOTHOYO_DRY_RUN=1 NOTHOYO_XXMI_API="file://$work/no-releases" menu 1)
check "with Genshin, the installer tries to download XXMI" \
  grep -q "file://$work/no-releases" "$home/Library/Logs/NotHoyo/nothoyo-xxmi.log"
check "without a word about it" sh -c '! grep -q XXMI "$1"' - "$work/out"
cp "$work/shortcuts-before.vdf" "$config/shortcuts.vdf"
# The menu offers to open XXMI's folder once a game has its files, but not for a failed download's
# empty folder.
mkdir -p "$support/NotHoyo/XXMI/.nothoyo"
check "a failed download's empty folder" menu 8
check "doesn't add the option" sh -c '! grep -q "Open the XXMI Mods folder" "$1"' - "$work/out"
mkdir -p "$support/NotHoyo/XXMI/GIMI/Mods"
check "the menu's Mods folder" menu "4 9"
check "is offered once there is one" grep -qx "  4  Open the XXMI Mods folder" "$work/out"
same "and comes back to the menu" 2 "$(grep -c "^  9  Quit" "$work/out")"
rm -r "${support:?}/NotHoyo/XXMI"

check "--prefixes" installer --prefixes
check "--logs" installer --logs
check "makes a zip on the Desktop" sh -c 'ls "$1"/*.zip > /dev/null 2>&1' - "$home/Desktop"

mkdir -p "$support/NotHoyo"
"$root/build/nothoyo-steam" add-shortcut "$config/shortcuts.vdf" 3000000002 "Honkai: Star Rail" \
  "$work/StarRail.exe" "$work" "NOTPROTON_NOTHOYO_STARRAIL=1 %command%"
cp "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"
# Which HoYoPlay is downloaded: China's on a Mac set to mainland China, unless --global says
# otherwise. Steam, macOS's region and HoYoPlay's setup are stand-ins.
printf '#!/bin/sh\nexit 1\n' > "$work/fakebin/pgrep"
printf '#!/bin/sh\necho "$FAKE_LOCALE"\n' > "$work/fakebin/defaults"
printf '#!/bin/sh\n' > "$work/fakebin/osascript"
chmod +x "$work/fakebin/pgrep" "$work/fakebin/defaults" "$work/fakebin/osascript"
printf '#!/bin/sh\ncp "$2" "%s/setup-ran"\n' "$work" > "$steam/compatibilitytools.d/notproton-fex-1/run"
echo global > "$work/global.exe"
echo cn > "$work/cn.exe"
setup() {
  rm -f "$work/setup-ran"
  FAKE_LOCALE=$1 NOTHOYO_HOYOPLAY_SETUP="file://$work/global.exe" \
    NOTHOYO_HOYOPLAY_SETUP_CN="file://$work/cn.exe" installer --yes ${2+"$2"}
  cat "$work/setup-ran" 2> /dev/null
}
# These only run with no HoYoPlay in Steam yet.
cp "$config/shortcuts.vdf" "$work/with-hoyoplay.vdf"
"$root/build/nothoyo-steam" remove-shortcut "$config/shortcuts.vdf" 3000000001
cp "$config/shortcuts.vdf" "$work/without-hoyoplay.vdf"
same "a Mac set to China gets China's HoYoPlay" cn "$(setup zh_CN)"
check "saying why, and how to get the global one" grep -q "run this again with --global" "$work/out"
cp "$work/without-hoyoplay.vdf" "$config/shortcuts.vdf"
check "turning HoYoPlay down" menu 7
check "still leads to the menu" grep -qx "  7  Quit" "$work/out"
check "offering both HoYoPlays" sh -c 'grep -q "^  2  Install the global" "$1" && grep -q "^  3  Install HoYoPlay for mainland" "$1"' - "$work/out"
check "but no repair, with nothing to repair" sh -c '! grep -q "^  [0-9]  Repair" "$1"' - "$work/out"
same "unless --global says otherwise" global "$(setup zh_CN --global)"
cp "$work/without-hoyoplay.vdf" "$config/shortcuts.vdf"
same "other Macs get the global one" global "$(setup en_US)"
check "without a word about China's" sh -c '! grep -q "mainland China" "$1"' - "$work/out"
cp "$work/without-hoyoplay.vdf" "$config/shortcuts.vdf"
same "unless --cn says otherwise" cn "$(setup en_US --cn)"
cp "$work/with-hoyoplay.vdf" "$config/shortcuts.vdf"
same "nor once HoYoPlay is in Steam" "" "$(setup zh_CN)"

# China's HoYoPlay goes beside the global one, in a shortcut and prefix of its own.
printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0] 1\n' > "$hyp/../../../user.reg"
# Its FEX tool's build has CrossArch, and the setup notes which emulator it ran on.
echo fex > "$steam/compatibilitytools.d/notproton-fex-1/flavor"
echo 1 > "$steam/compatibilitytools.d/notproton-fex-1/build"
lib="$support/notproton/runners/crossover-1/CrossOver/lib/apple_crossarchitecture/wine/aarch64-windows"
mkdir -p "$lib" && touch "$lib/libcrossarchitecture.dll"
export NOTHOYO_TEST_EMU="$work/emu"
cat > "$steam/compatibilitytools.d/notproton-fex-1/run" << 'EOF2'
#!/bin/sh
echo "${CX_X86_EMULATOR-}" > "$NOTHOYO_TEST_EMU"
mkdir -p "$STEAM_COMPAT_DATA_PATH/pfx/drive_c/Program Files/HoYoPlay"
touch "$STEAM_COMPAT_DATA_PATH/pfx/drive_c/Program Files/HoYoPlay/launcher.exe"
printf '[Software\\\\miHoYo\\\\HYP\\\\1_1] 1\n' > "$STEAM_COMPAT_DATA_PATH/pfx/user.reg"
EOF2
export NOTHOYO_HOYOPLAY_SETUP="file://$work/global.exe" NOTHOYO_HOYOPLAY_SETUP_CN="file://$work/cn.exe"
check "--cn with the global HoYoPlay in Steam" menu 8 --yes --cn
cn_id=$("$root/build/nothoyo-steam" find-shortcut "$config/shortcuts.vdf" "米哈游启动器")
check "adds 米哈游启动器" test -n "$cn_id"
same "its setup runs on CrossArch" crossarch "$(cat "$work/emu" 2> /dev/null)"
hyp_opts="NOTPROTON_NOTHOYO_HOYOPLAY=1 CX_GRAPHICS_BACKEND=dxmt CX_X86_EMULATOR=crossarch"
hyp_opts="$hyp_opts WINEMSYNC=1 NOTPROTON_GAME_MODE=0 %command%"
cn_opts=$("$root/build/nothoyo-steam" shortcuts "$config/shortcuts.vdf" | awk -F'\t' -v id="$cn_id" '$1 == id { print $3 }')
same "and its shortcut starts on CrossArch and DXMT, without the overlay" "$hyp_opts" "$cn_opts"
same "and Steam's overlay off" 0 "$(grep -A2 "\"$((cn_id - 4294967296))\"" "$config/localconfig.vdf" | tail -1 | tr -cd 0-9)"
check "then shows the menu" grep -qx "What would you like to do?" "$work/out"
check "with both to reinstall" grep -qx "  3  Reinstall 米哈游启动器" "$work/out"
check "saying it's there any time" grep -q "Run it again any time to come back here" "$work/out"
check "instead of the note" sh -c '! grep -q "Run this installer again any time" "$1"' - "$work/out"
check "with a prefix of its own" test "$cn_id" != 3000000001 -a -f "$steam/steamapps/compatdata/$cn_id/pfx/user.reg"
check "and keeps the global one" sh -c '"$1" shortcuts "$2" | cut -f1 | grep -qx 3000000001' - "$root/build/nothoyo-steam" "$config/shortcuts.vdf"
check "a second run finds it" installer --yes --cn
check "rather than installing it again" grep -q "You already have a 米哈游启动器 shortcut" "$work/out"
check "and without the note for a first setup" sh -c '! grep -q "Run this installer again" "$1"' - "$work/out"

# Steam turns a quit down while HoYoPlay still counts as running, so the installer asks again.
cp "$work/fakebin/pgrep" "$work/pgrep-aside"
cp "$work/fakebin/osascript" "$work/osascript-aside"
printf '#!/bin/sh\n[ -f "%s/steam-up" ]\n' "$work" > "$work/fakebin/pgrep"
printf '#!/bin/sh\necho quit >> "%s/quits"\n[ "$(grep -c . "%s/quits")" -lt 2 ] || rm -f "%s/steam-up"\n' "$work" "$work" "$work" \
  > "$work/fakebin/osascript"
touch "$work/steam-up"
rm -f "$work/quits"
check "a repair with Steam open" installer --yes --repair
same "asks Steam to quit again when it turns the first down" 2 "$(grep -c . "$work/quits")"
cp "$work/pgrep-aside" "$work/fakebin/pgrep"
cp "$work/osascript-aside" "$work/fakebin/osascript"

# HoYoPlay's setup can't install over a HoYoPlay that's running.
printf '#!/bin/sh\necho "/x/run waitforexitandrun %s/launcher.exe"\n' "$hyp" > "$work/fakebin/ps"
chmod +x "$work/fakebin/ps"
rm -f "$work/emu"
fails_ok "reinstalling a HoYoPlay that's running" installer --yes --reinstall
check "says to quit it first" grep -q "Quit HoYoPlay first" "$work/out"
check "without running its setup" test ! -e "$work/emu"
rm -f "$work/fakebin/ps"
check "with both, the menu" menu 8
check "names both" grep -qx "NotHoyo, HoYoPlay and 米哈游启动器 are already set up." "$work/out"
check "offers to reinstall each" sh -c 'grep -qx "  2  Reinstall HoYoPlay" "$1" && grep -qx "  3  Reinstall 米哈游启动器" "$1"' - "$work/out"
check "with both, --repair" installer --yes --repair
check "resets each shortcut just once" sh -c '[ "$(grep -c "back to NotHoyo'"'"'s defaults" "$1")" = 2 ]' - "$work/out"
check "and neither region to add" sh -c '! grep -q "^  [0-9]  Install" "$1"' - "$work/out"
check "and with --cn, the same menu" menu 8 --cn
check "still names both" grep -qx "NotHoyo, HoYoPlay and 米哈游启动器 are already set up." "$work/out"
check "updating from the menu" menu 1
check "starts from the global one" grep -q "You already have a HoYoPlay shortcut" "$work/out"
# With only China's in Steam and no --cn, it's still called by its own name.
cp "$config/shortcuts.vdf" "$work/both.vdf"
"$root/build/nothoyo-steam" remove-shortcut "$config/shortcuts.vdf" 3000000001
check "with only China's" installer --yes
check "it's found as 米哈游启动器" grep -q "You already have a 米哈游启动器 shortcut" "$work/out"
check "everywhere" grep -q "Checking 米哈游启动器 and your games" "$work/out"
cp "$work/both.vdf" "$config/shortcuts.vdf"
"$root/build/nothoyo-steam" remove-shortcut "$config/shortcuts.vdf" "$cn_id"
printf '#!/bin/sh\n' > "$steam/compatibilitytools.d/notproton-fex-1/run"
"$root/build/nothoyo-steam" shortcuts "$config/shortcuts.vdf" | grep -q StarRail \
  || "$root/build/nothoyo-steam" add-shortcut "$config/shortcuts.vdf" 3000000002 "Honkai: Star Rail" \
       "$work/StarRail.exe" "$work" "NOTPROTON_NOTHOYO_STARRAIL=1 %command%"
cp "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"

printf '3000000001\t%s\n' "$hyp/launcher.exe" > "$support/NotHoyo/prefixes"
# Uninstalling from the menu comes back to one that only offers to install it again.
cp -R "$plugins" "$work/plugins-aside"
cp -R "$support/NotHoyo" "$work/remembered-aside"
check "uninstalling from the menu" menu "7 2"
check "offers to install it again" grep -qx "  1  Install NotHoyo" "$work/out"
check "or to quit" grep -qx "  2  Quit" "$work/out"
check "and nothing else" sh -c '! sed -n "/is uninstalled/,\$p" "$1" | grep -q "^  3  "' - "$work/out"
check "leaving it uninstalled" test ! -e "$plugins/nothoyo" -a ! -e "$plugins/nothoyo.conf"
rm -rf "$plugins" "$support/NotHoyo"
cp -R "$work/plugins-aside" "$plugins"
cp -R "$work/remembered-aside" "$support/NotHoyo"
check "uninstalling and installing again" menu "7 1 8"
check "puts it back" grep -q "has been installed" "$work/out"
check "with its files" test -f "$plugins/nothoyo/nothoyo" -a -f "$plugins/nothoyo.conf"
same "and the whole menu again" 2 "$(menus)"
rm -rf "$plugins" "$support/NotHoyo"
cp -R "$work/plugins-aside" "$plugins"
cp -R "$work/remembered-aside" "$support/NotHoyo"

# Managing prefixes, in a real terminal as it asks before each step. The Trash is a folder here.
# HoYoPlay has Genshin inside it, while Star Rail is installed elsewhere.
compat="$steam/steamapps/compatdata"
cp "$work/shortcuts-before.vdf" "$config/shortcuts.vdf"
gi="$hyp/games/Genshin Impact game/GenshinImpact.exe"
mkdir -p "$(dirname "$gi")" "$compat/3000000002/pfx" "$work/trash" "$work/openbin"
touch "$gi"
cp "$hyp/../../../user.reg" "$work/user.reg"
printf '\n[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\hk4e_global] 1\n"GameInstallPath"="C:\\\\Program Files\\\\HoYoPlay\\\\games\\\\Genshin Impact game"\n' \
  >> "$hyp/../../../user.reg"
"$root/build/nothoyo-steam" add-shortcut "$config/shortcuts.vdf" 3000000003 "Genshin Impact" "$gi" "$(dirname "$gi")" \
  "NOTPROTON_NOTHOYO_GENSHIN=1 %command%"
cp "$config/shortcuts.vdf" "$work/three.vdf"
cp -R "$compat" "$work/compat-aside"
printf '3000000002\t%s\n' "$work/StarRail.exe" >> "$work/remembered-aside/prefixes"
printf '#!/bin/sh\nmv "$1" "%s/trash/"\n' "$work" > "$work/trash.sh"
printf '#!/bin/sh\nexit 0\n' > "$work/openbin/pgrep"
chmod +x "$work/trash.sh" "$work/openbin/pgrep"
cat > "$work/answers.exp" <<'EOF2'
set timeout 30
spawn -noecho sh {*}[split [lindex $argv 0] "|"]
foreach {question answer} [lrange $argv 1 end] {
  expect {
    $question {}
    timeout { puts "NEVER ASKED: $question"; exit 1 }
    eof { puts "NEVER ASKED: $question"; exit 1 }
  }
  send "$answer\r"
}
expect {
  eof {}
  timeout { puts "NEVER ASKED: for the end"; exit 1 }
}
EOF2
# answers <option> <question> <answer> ...: starts over from the same prefixes and shortcuts.
answers() {
  rm -rf "${plugins:?}" "${support:?}/NotHoyo" "${compat:?}" "${work:?}/trash"
  cp -R "$work/plugins-aside" "$plugins"
  cp -R "$work/remembered-aside" "$support/NotHoyo"
  cp -R "$work/compat-aside" "$compat"
  cp "$work/three.vdf" "$config/shortcuts.vdf"
  mkdir "$work/trash"
  [ -z "${extra-}" ] || more_prefixes
  option=$1
  shift
  HOME="$home" PATH="${bins-}$work/fakebin:$PATH" NOTHOYO_TRASH="${trash_bin-$work/trash.sh}" \
    /usr/bin/expect "$work/answers.exp" "$release/nothoyo.sh${option:+|$option}" "$@" 2>&1 | tr -d '\r' > "$work/out"
  ! grep -q "NEVER ASKED" "$work/out"
}
trashed() { ls "$work/trash" | tr '\n' ' ' | sed 's/ $//'; }
in_steam() { "$root/build/nothoyo-steam" shortcuts "$config/shortcuts.vdf" | cut -f1 | sort | tr '\n' ' ' | sed 's/ $//'; }
everything="3000000001 3000000002 3000000003"
pick="Choose a prefix to remove"
sr="Move Honkai: Star Rail's prefix"
hoyo="Move HoYoPlay's prefix"

check "the prefix menu" answers --prefixes "$pick" ""
check "says which games HoYoPlay's holds" grep -qx "     Holds these games: Genshin Impact" "$work/out"
check "and that a game's prefix isn't the game" grep -q "Removing a game's prefix doesn't uninstall the game" "$work/out"
check "with no second page to turn to" sh -c '! grep -q "Next page" "$1"' - "$work/out"
same "and Return leaves everything alone" "|$everything" "$(trashed)|$(in_steam)"
check "from the installer's menu" answers "" "Choose 1-8" 5 "$pick" 0 "Choose 1-8" 8
check "Return at a prefix's question" answers --prefixes "$pick" 2 "$sr" "" "$pick" ""
same "keeps it" "|$everything" "$(trashed)|$(in_steam)"
check "removing a game's, but not its shortcut" answers --prefixes "$pick" 2 "$sr" y "Star Rail's Steam shortcut too" "" "$pick" ""
same "keeps the shortcut" "3000000002|$everything" "$(trashed)|$(in_steam)"
check "saying the game stays installed" grep -q "The game itself stays installed" "$work/out"
check "and that the Trash needs emptying" grep -q "until you empty the Trash" "$work/out"
check "removing its shortcut too" answers --prefixes "$pick" 2 "$sr" y "Star Rail's Steam shortcut too" y "$pick" ""
same "removes just that one" "3000000002|3000000001 3000000003" "$(trashed)|$(in_steam)"
check "removing HoYoPlay's" answers --prefixes "$pick" 1 "$hoyo" y "$pick" ""
same "removes its shortcut and those of the games inside" "3000000001|3000000002" "$(trashed)|$(in_steam)"
check "after naming them" grep -q "the games inside it: Genshin Impact" "$work/out"
trash_bin=/usr/bin/false
check "a Trash that fails" answers --prefixes "$pick" 1 "$hoyo" y "$pick" ""
same "changes nothing" "|$everything" "$(trashed)|$(in_steam)"
check "keeping HoYoPlay" test -f "$hyp/launcher.exe"
unset trash_bin
bins="$work/openbin:"
check "keeping Steam open" answers --prefixes "$pick" 1 "$hoyo" y "Close it now" n "$pick" ""
same "changes nothing either" "|$everything" "$(trashed)|$(in_steam)"
unset bins

check "Return at removing all" answers --prefixes "$pick" 8 "Move all 2 prefixes" "" "$pick" ""
same "removes none" "|$everything" "$(trashed)|$(in_steam)"
check "removing all, then keeping NotHoyo" answers --prefixes "$pick" 8 "Move all 2 prefixes" y "Uninstall NotHoyo too" ""
same "removes every prefix and shortcut" "3000000001 3000000002|" "$(trashed)|$(in_steam)"
check "but not NotHoyo" test -f "$plugins/nothoyo/nothoyo"
check "removing all, then NotHoyo" answers --prefixes "$pick" 8 "Move all 2 prefixes" y "Uninstall NotHoyo too" y \
  "Remove NotHoyo's logs too" ""
check "uninstalls it" test ! -e "$plugins/nothoyo" -a ! -e "$plugins/nothoyo.conf"
check "without asking about prefixes again" sh -c '! grep -q "Choose prefixes to remove" "$1"' - "$work/out"
check "removing them one by one" answers --prefixes "$pick" 2 "$sr" y "Star Rail's Steam shortcut too" n "$pick" 1 "$hoyo" y "Uninstall NotHoyo too" ""
check "offers the same after the last" grep -q "NotHoyo has no prefixes left" "$work/out"

check "uninstalling, with Return for the prefixes" answers --uninstall "Choose prefixes to remove too" "" "Remove them from Steam" n \
  "Remove NotHoyo's logs too" ""
check "and the logs" test -f "$home/Library/Logs/NotHoyo/nothoyo-install.log"
same "keeps them and the shortcuts" "|$everything" "$(trashed)|$(in_steam)"
check "and says how much space they take" grep -q "Your games and their prefixes take up [0-9]" "$work/out"
check "uninstalling, picking one to remove" answers --uninstall "Choose prefixes to remove too" y "$pick" 2 "$sr" y \
  "Star Rail's Steam shortcut too" y "$pick" 0 "Remove them from Steam" y "Remove NotHoyo's logs too" y
check "along with the logs, when asked to" test ! -e "$home/Library/Logs/NotHoyo"
same "removes that one and every shortcut" "3000000002|" "$(trashed)|$(in_steam)"
check "keeping a copy of them as they were" sh -c '"$1" shortcuts "$2" | grep -q NOTPROTON_NOTHOYO_HOYOPLAY=1' \
  - "$root/build/nothoyo-steam" "$config/shortcuts.vdf.before-nothoyo-uninstall"
check "where 0 carries on uninstalling" grep -qx "  0  Continue uninstalling NotHoyo" "$work/out"
check "and NotHoyo is gone" test ! -e "$plugins/nothoyo"
check "while HoYoPlay stays" test -f "$hyp/launcher.exe"

# More prefixes than fit on one page of seven.
more_prefixes() {
  for i in 1 2 3 4 5 6 7; do
    mkdir -p "$compat/350000000$i/pfx"
    printf '350000000%s\t/Games/GI/GenshinImpact.exe\n' "$i" >> "$support/NotHoyo/prefixes"
  done
}
extra=1
check "turning pages, back to the first" answers --prefixes "$pick" 9 "$pick" 9 "$pick" ""
same "counts both" "1 2 1" "$(sed -n 's/.*this is \([0-9]\) of 2.*/\1/p' "$work/out" | tr '\n' ' ' | sed 's/ $//')"
check "the second page's first" answers --prefixes "$pick" 9 "$pick" 1 "Move Genshin Impact's prefix" y "$pick" ""
same "is the eighth prefix" 3500000006 "$(trashed)"
check "a number that page doesn't have" answers --prefixes "$pick" 9 "$pick" 5 "$pick" ""
same "does nothing" "" "$(trashed)"
check "removing all from the first page" answers --prefixes "$pick" 8 "Move all 9 prefixes" y "Uninstall NotHoyo too" ""
same "covers both" 9 "$(trashed | wc -w | tr -d ' ')"
unset extra
answers --prefixes "$pick" "" > /dev/null

# The Support and Troubleshooting buttons on a shortcut's page. A dialog stand-in notes what each says.
mkdir -p "$work/says" "$home/Library/Logs/NotHoyo" "$support/NotHoyo/XXMI/.nothoyo"
printf '#!/bin/sh\nprintf "%%s\\n" "$2" >> "%s/said"\n' "$work" > "$work/says/osascript"
chmod +x "$work/says/osascript"
button() {
  rm -f "$work/said"
  HOME="$home" PATH="$work/says:$work/fakebin:$PATH" NOTHOYO_TRASH="$work/trash.sh" NOTPROTON_TARGET="$1" \
    NOTPROTON_COMPATDATA="$compat/$2" sh "$plugins/nothoyo/nothoyo" button "$2" "$3" "$4" > /dev/null 2>&1
}
# Whether the zip on the Desktop has a file matching $1. With ! first, whether it doesn't.
zipped() {
  if [ "$1" = ! ]; then ! zipped "$2"; else /usr/bin/unzip -Z1 "$home"/Desktop/*.zip | grep -q "$1"; fi
}
echo star > "$compat/3000000002/notproton-run.log"
mkdir -p "$compat/3000000003/pfx"
echo "NOTPROTON_NOTHOYO_GENSHIN=1" > "$compat/3000000003/notproton-run.log"
echo fetched > "$home/Library/Logs/NotHoyo/nothoyo-xxmi.log"
printf '1.5.0 2.4.3\nabc\n' > "$support/NotHoyo/XXMI/.nothoyo/SRMI"
rm -f "$home"/Desktop/*.zip
check "Save Logs on a game's page" button "$work/StarRail.exe" 3000000002 NOTPROTON_NOTHOYO_SUPPORT 2
check "names the game in the zip" sh -c 'ls "$1"/"NotHoyo logs, Honkai Star Rail "*.zip > /dev/null' - "$home/Desktop"
check "with that game's logs" zipped "3000000002 StarRail notproton-run.log"
check "but not another game's" zipped ! 3000000003
check "with XXMI's log" zipped nothoyo-xxmi.log
check "and its SRMI versions" zipped "XXMI SRMI.txt"
check "and the About list" zipped about.txt
check "saying where it went" grep -q "Saved your logs to your Desktop" "$work/said"
rm -f "$home"/Desktop/*.zip
check "Save Logs on HoYoPlay's page" button "$hyp/launcher.exe" 3000000001 NOTPROTON_NOTHOYO_HOYOPLAY_SUPPORT 2
check "has Star Rail's logs" zipped "3000000002 StarRail"
check "and Genshin's" zipped "3000000003 GenshinImpact"
rm -f "$home"/Desktop/*.zip
check "Reset Prefix, answered with Cancel" button "$gi" 3000000003 NOTPROTON_NOTHOYO_TROUBLESHOOTING 1
check "asks first, saying settings reset but the login stays" grep -q "resets settings like resolution and language. The game and your login" "$work/said"
same "and leaves the prefix" "" "$(trashed)"
fails_ok "Reset Prefix on HoYoPlay's prefix" button "$hyp/launcher.exe" 3000000001 NOTPROTON_NOTHOYO_TROUBLESHOOTING 1
check "says only a game's can be reset" grep -q "Only a game's prefix can be reset here" "$work/said"
fails_ok "a Troubleshooting button NotHoyo doesn't have" button "$gi" 3000000003 NOTPROTON_NOTHOYO_TROUBLESHOOTING 2
rm -r "${support:?}/NotHoyo/XXMI" "${home:?}/Library/Logs/NotHoyo/nothoyo-xxmi.log" "${compat:?}/3000000003"

# An unzipped release offers the latest one. Here that's this build with a higher version, signed with a test key.
mine=$(cat "$root/VERSION")
v9="$work/rel/download/v9.9.9"
mkdir -p "$v9" "$work/newer"
cp -R "$release" "$work/newer/"
echo 9.9.9 > "$work/newer/NotHoyo/plugins/nothoyo/VERSION"
(cd "$work/newer" && ditto -c -k --norsrc --noextattr --keepParent NotHoyo "$v9/NotHoyo.zip")
cp "$release/nothoyo.sh" "$v9/"
ssl=/usr/bin/openssl
$ssl ecparam -name secp384r1 -genkey -noout -out "$work/key.pem" 2> /dev/null
(cd "$v9" && { echo "NotHoyo 9.9.9"; shasum -a 256 NotHoyo.zip nothoyo.sh; } > NotHoyo.sha256)
$ssl dgst -sha256 -sign "$work/key.pem" "$v9/NotHoyo.sha256" | $ssl base64 -A > "$v9/NotHoyo.sha256.sig"
printf '{"tag_name":"v9.9.9","body":""}' > "$work/rel/latest.json"
NOTHOYO_RELEASE_KEY=$($ssl ec -in "$work/key.pem" -pubout -outform DER 2> /dev/null | $ssl base64 -A)
export NOTHOYO_RELEASE_KEY NOTHOYO_RELEASES="file://$work/rel" NOTHOYO_RELEASES_API="file://$work/rel/latest.json" \
  NOTHOYO_PATCH_ZIP="file://$work/patch.zip" NOTHOYO_PATCH_SHA256="$sha"
has() { test "$(cat "$plugins/nothoyo/VERSION")" = "$1"; }
check "an older zip asks about the latest" answers "" "Choose 1-8" 1 "Install 9.9.9 instead" "" "Choose 1-8" 8
check "naming both versions" grep -qx "NotHoyo 9.9.9 is available, and this installer has $mine." "$work/out"
check "and Return installs it" has 9.9.9
same "with one menu before it and one after" 2 "$(menus)"
check "answering no" answers "" "Choose 1-8" 1 "Install 9.9.9 instead" n "Choose 1-8" 8
check "installs the zip's own" has "$mine"
answers "" "Choose 1-8" 8
cp -R "$work/plugins-aside" "$work/plugins-kept"
echo 9.9.9 > "$work/plugins-aside/nothoyo/VERSION"
check "even over a newer one" answers "" "Choose 1-8" 1 "Install 9.9.9 instead" n "Choose 1-8" 8
check "without asking twice" has "$mine"
rm -r "$work/plugins-aside" && mv "$work/plugins-kept" "$work/plugins-aside"
echo changed >> "$v9/nothoyo.sh"
check "a release that isn't signed" answers "" "Choose 1-8" 1 "Install 9.9.9 instead" y "Install $mine anyway" "" "Choose 1-8" 8
check "isn't installed, and neither is the old one unless asked" grep -qx "Nothing was changed." "$work/out"
answers "" "Choose 1-8" 8
check "without a terminal, the zip's own is installed" installer --yes
check "with no question" sh -c '! grep -q "9.9.9" "$1"' - "$work/out"
check "and it's the one that's there" has "$mine"
export NOTHOYO_RELEASES="" NOTHOYO_RELEASES_API=""

installer --yes --prefixes
check "--yes only lists them" sh -c 'grep -q "3000000001  HoYoPlay" "$1" && ! grep -q "Choose a prefix" "$1"' - "$work/out"
rm -r "${compat:?}/3000000002"
cp "$work/user.reg" "$hyp/../../../user.reg"
cp "$work/shortcuts-before.vdf" "$config/shortcuts.vdf"
sed -i '' '/^3000000002/d' "$work/remembered-aside/prefixes"
rm -rf "$plugins" "$support/NotHoyo"
mv "$work/plugins-aside" "$plugins"
mv "$work/remembered-aside" "$support/NotHoyo"
cp "$work/shortcuts-before.vdf" "$config/shortcuts.vdf"
mkdir -p "$support/NotHoyo/XXMI/GIMI/Mods"
echo mine > "$support/NotHoyo/XXMI/GIMI/Mods/mod.ini"
check "--uninstall" installer --uninstall
check "counts NotHoyo's shortcuts" grep -q "2 of your Steam shortcuts use NotHoyo" "$work/out"
check "and warns about Star Rail's" grep -q "Star Rail won't start properly without NotHoyo" "$work/out"
check "removes the plugin" test ! -e "$plugins/nothoyo" -a ! -e "$plugins/nothoyo.conf" -a ! -e "$plugins/translations/nothoyo"
check "and leaves other plugins' translations" test -f "$plugins/translations/other/it.lang"
check "and what NotHoyo remembered" test ! -e "$support/NotHoyo/prefixes"
check "but keeps the player's mods unless asked" test -f "$support/NotHoyo/XXMI/GIMI/Mods/mod.ini"
check "and says where" grep -q "Your mods are still in .*NotHoyo/XXMI" "$work/out"
check "but keeps the shortcuts" cmp -s "$config/shortcuts.vdf" "$work/shortcuts-before.vdf"
check "and says how much space the prefixes take" grep -q "Your games and their prefixes take up" "$work/out"
check "without listing each one" sh -c '! grep -q "^  3000000001" "$1"' - "$work/out"
check "and the logs" test -f "$home/Library/Logs/NotHoyo/nothoyo-install.log"
check "--uninstall with only leftovers, like the mods" installer --uninstall
check "says the plugin is already gone" grep -q "plugin is already gone" "$work/out"
check "and still keeps the mods" test -f "$support/NotHoyo/XXMI/GIMI/Mods/mod.ini"
echo data > "$support/NotHoyo/zzz-dx12"
mkdir -p "$home/Library/Caches/NotHoyo"
check "with mods and logs to remove" /usr/bin/env HOME="$home" PATH="$work/fakebin:$PATH" /usr/bin/expect "$work/answers.exp" \
  "$release/nothoyo.sh|--uninstall" "the mods in it too" y "Remove NotHoyo's logs too" y > "$work/out"
check "everything is gone" test ! -e "$support/NotHoyo" -a ! -e "$home/Library/Caches/NotHoyo" -a ! -e "$home/Library/Logs/NotHoyo"
fails_ok "--uninstall with nothing left" installer --uninstall
fails_ok "--logs with nothing installed" installer --logs
fails_ok "--prefixes with nothing installed" installer --prefixes
check "--help" installer --help
check "lists the options" grep -q -- "--uninstall" "$work/out"
check "including the region" grep -q -- "--cn" "$work/out"
fails_ok "an unknown option" installer --bogus
check "points to --help" grep -q "Run it with --help" "$work/out"

finish
