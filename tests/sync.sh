#!/bin/sh
# Checks `nothoyo sync` against a made-up home with Steam, a HoYoPlay prefix and some games, so the
# real Steam is never touched and nothing is downloaded.
set -u
suite=sync
. "$(dirname "$0")/lib.sh"
helper=$(steam_helper)

mkdir -p "$work/bin"
cp "$root/tools/nothoyo" "$helper" "$work/bin/"
export HOME="$work/home" TMPDIR="$work" NOTHOYO_STEAM_OPEN=0 NOTHOYO_NO_ART=1 NOTHOYO_MACOS=27.0 NOTHOYO_ROSETTA=1
nothoyo() { sh "$work/bin/nothoyo" "$@"; }

steam="$HOME/Library/Application Support/Steam"
config="$steam/userdata/1/config"
vdf="$config/shortcuts.vdf"
mkdir -p "$config" "$steam/config"
printf '"UserLocalConfigStore"\n{\n}\n' > "$config/localconfig.vdf"
for t in np-fex:fex np-ros:rosetta; do
  mkdir -p "$steam/compatibilitytools.d/${t%%:*}"
  echo "${t#*:}" > "$steam/compatibilitytools.d/${t%%:*}/flavor"
  echo 1 > "$steam/compatibilitytools.d/${t%%:*}/build"
done
# Build 1's runner has CrossArch, and D3DMetal for ARM64.
lib="$HOME/Library/Application Support/notproton/runners/crossover-1/CrossOver/lib"
crossarch="$lib/apple_crossarchitecture/wine/aarch64-windows/libcrossarchitecture.dll"
gptk="$lib/apple_gptk/wine/aarch64-windows/d3d11.dll"
mkdir -p "$(dirname "$crossarch")" "$(dirname "$gptk")"
touch "$crossarch" "$gptk"
cat > "$steam/config/config.vdf" <<'EOF'
"InstallConfigStore"
{
	"Software"
	{
		"Valve"
		{
			"Steam"
			{
				"CompatToolMapping"
				{
					"3000000001"
					{
						"name"		"np-fex"
						"config"		""
						"priority"		"250"
					}
				}
			}
		}
	}
}
EOF

# HoYoPlay's shortcut, with its prefix under its id, and the player's own shortcut.
pfx="$steam/steamapps/compatdata/3000000001/pfx"
hyp="$pfx/drive_c/Program Files/HoYoPlay"
mkdir -p "$hyp"
touch "$hyp/launcher.exe"
"$helper" add-shortcut "$vdf" 3000000001 HoYoPlay "$hyp/launcher.exe" "$hyp" "NOTPROTON_NOTHOYO_HOYOPLAY=1 %command%"
mkdir -p "$work/other"
touch "$work/other/Other.exe"
"$helper" add-shortcut "$vdf" 3000000002 Other "$work/other/Other.exe" "$work/other" "%command%"

# Star Rail in HoYoPlay's games folder, ZZZ on drive D:, both in HoYoPlay's registry. HI3's
# files are in the games folder but HoYoPlay doesn't list it.
sr="$hyp/games/Star Rail Games/StarRail.exe"
d="$work/drive_d"
zzz="$d/Games/ZZZ/ZenlessZoneZero.exe"
mkdir -p "$(dirname "$sr")" "$(dirname "$zzz")" "$hyp/games/BH3 Game" "$pfx/dosdevices"
touch "$sr" "$zzz" "$hyp/games/BH3 Game/BH3.exe"
ln -s "$d" "$pfx/dosdevices/d:"
registry() {
  {
    printf 'WINE REGISTRY Version 2\n\n'
    printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0] 1\n"InstallPath"="C:\\\\Program Files\\\\HoYoPlay"\n\n'
    for g in "$@"; do
      case "$g" in
        sr) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\hkrpg_global] 1\n"GameInstallPath"="C:\\\\Program Files\\\\HoYoPlay\\\\games\\\\Star Rail Games"\n\n' ;;
        zzz) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\nap_global] 1\n"GameInstallPath"="D:/Games/ZZZ"\n\n' ;;
        hi3g) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\bh3_globalglb_official] 1\n"GameInstallPath"="C:\\\\Program Files\\\\HoYoPlay\\\\games\\\\HI3 Global"\n\n' ;;
        hi3s) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\bh3_globaloverseas_official] 1\n"GameInstallPath"="C:\\\\Program Files\\\\HoYoPlay\\\\games\\\\HI3 SEA"\n\n' ;;
        pp2) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\hyg_global] 1\n"GameInstallPath"="E:/Moved PP"\n\n' ;;
        pp) printf '[Software\\\\Cognosphere\\\\HYP\\\\1_0\\\\hyg_global] 1\n"GameInstallPath"="E:/PP"\n\n' ;;
      esac
    done
  } > "$pfx/user.reg"
}
registry sr zzz

ids() { "$helper" shortcuts "$vdf" | cut -f1 | tr '\n' ' ' | sed 's/ $//'; }
opts_of() { "$helper" shortcuts "$vdf" | awk -F'\t' -v exe="$1" '$2 == exe { print $3 }'; }
id_of() { "$helper" shortcuts "$vdf" | awk -F'\t' -v exe="$1" '$2 == exe { print $1 }'; }

fails_ok "check sees the missing games" nothoyo sync check "$hyp"
cp "$vdf" "$work/before.vdf"
fails_ok "apply refuses while Steam is open" sh -c 'NOTHOYO_STEAM_OPEN=1 sh "$1" sync apply "$2" 2> /dev/null' - "$work/bin/nothoyo" "$hyp"
check "and changes nothing" cmp -s "$vdf" "$work/before.vdf"

check "apply" sh -c 'sh "$1" sync apply "$2" > "$3"' - "$work/bin/nothoyo" "$hyp" "$work/apply.log"
check "the old shortcuts are backed up" cmp -s "$vdf.before-nothoyo-sync" "$work/before.vdf"
# The launch options NotHoyo gives a shortcut on CrossArch: its rows, the graphics options, any
# game-only ones, then what every launch gets.
on_crossarch="CX_GRAPHICS_BACKEND=dxmt CX_X86_EMULATOR=crossarch"
every_launch="WINEMSYNC=1 NOTPROTON_GAME_MODE=0 %command%"
sr_opts="NOTPROTON_NOTHOYO_STARRAIL=1 NOTPROTON_NOTHOYO_STARRAIL_CUTSCENES=1 $on_crossarch"
sr_opts="$sr_opts NOTPROTON_FEX_OVERLAY=1 D3DM_ENABLE_METALFX=1 DXMT_ENABLE_NVEXT=1 $every_launch"
hyp_opts="NOTPROTON_NOTHOYO_HOYOPLAY=1 $on_crossarch $every_launch"
same "Star Rail's launch options" "$sr_opts" "$(opts_of "$sr")"
check "ZZZ, from drive D:, is added" test -n "$(id_of "$zzz")"
# The test's stand-in for GitHub has no releases, so the download that starts only gets as far as the log.
xxmi_log="$HOME/Library/Logs/NotHoyo/nothoyo-xxmi.log"
xxmi_state="$HOME/Library/Application Support/NotHoyo/XXMI/.nothoyo"
check "and starts downloading its XXMI" wait_for test -f "$xxmi_state/ZZMI.checked"
check "and Star Rail's" wait_for test -f "$xxmi_state/SRMI.checked"
check "which gets as far as the log" wait_for grep -q "$work/no-xxmi" "$xxmi_log"
same "HI3 isn't, as HoYoPlay doesn't list it" "" "$(id_of "$hyp/games/BH3 Game/BH3.exe")"
same "Star Rail goes to the FEX tool, for CrossArch" np-fex "$("$helper" tool-of "$steam/config/config.vdf" "$(id_of "$sr")")"
same "and so does ZZZ, as its build has D3DMetal for ARM64" np-fex "$("$helper" tool-of "$steam/config/config.vdf" "$(id_of "$zzz")")"
same "the launch picker's markers" "hkrpg hoyoplay nap " "$(ls "$hyp/NotHoyo/installed" | tr '\n' ' ')"
check "check is happy now" nothoyo sync check "$hyp"
# China's HoYoPlay keeps the same under miHoYo and 1_1.
cp "$pfx/user.reg" "$work/user.reg"
sed 's/Cognosphere\\\\HYP\\\\1_0/miHoYo\\\\HYP\\\\1_1/' "$work/user.reg" > "$pfx/user.reg"
check "and with China's registry" nothoyo sync check "$hyp"
# China's HoYoPlay marks its games for the picker's Chinese names instead.
printf '[General]\ncps=hyp_mihoyo\n' > "$hyp/config.ini"
nothoyo sync check "$hyp"
same "China's markers" "hkrpg_cn hoyoplay_cn nap_cn " "$(ls "$hyp/NotHoyo/installed" | tr '\n' ' ')"
rm "$hyp/config.ini"
nothoyo sync check "$hyp"
same "and global's back once it's global" "hkrpg hoyoplay nap " "$(ls "$hyp/NotHoyo/installed" | tr '\n' ' ')"
cp "$work/user.reg" "$pfx/user.reg"
cp "$vdf" "$work/after.vdf"
nothoyo sync apply "$hyp" > /dev/null
check "a second apply changes nothing" cmp -s "$vdf" "$work/after.vdf"

# China's HoYoPlay beside it is kept in step by either one's sync.
cnp="$steam/steamapps/compatdata/3000000003/pfx"
cnh="$cnp/drive_c/Program Files/miHoYo Launcher"
cn_sr="$cnh/games/Star Rail/StarRail.exe"
mkdir -p "$(dirname "$cn_sr")" && touch "$cnh/launcher.exe" "$cn_sr"
printf 'WINE REGISTRY Version 2\n\n[Software\\\\miHoYo\\\\HYP\\\\1_1\\\\hkrpg_cn] 1\n"GameInstallPath"="C:\\\\Program Files\\\\miHoYo Launcher\\\\games\\\\Star Rail"\n' > "$cnp/user.reg"
"$helper" add-shortcut "$vdf" 3000000003 "China" "$cnh/launcher.exe" "$cnh" "NOTPROTON_NOTHOYO_HOYOPLAY=1 %command%"
fails_ok "check sees the other HoYoPlay's game" nothoyo sync check "$hyp"
nothoyo sync apply "$hyp" > /dev/null
check "and apply adds it" test -n "$(id_of "$cn_sr")"
check "after which both are in step" nothoyo sync check "$cnh"
"$helper" remove-shortcut "$vdf" "$(id_of "$cn_sr")"
"$helper" remove-shortcut "$vdf" 3000000003
rm -rf "$steam/steamapps/compatdata/3000000003"
cp "$work/after.vdf" "$vdf"

# ZZZ is ready for DX12 on any backend but DXMT, in ARM64 and Rosetta 2 prefixes alike.
check "ZZZ is ready for DX12 in ARM64" nothoyo dx12 ready "$zzz"
"$helper" set-tool "$steam/config/config.vdf" "$(id_of "$zzz")" np-ros
check "and in Rosetta 2" nothoyo dx12 ready "$zzz"
zzz_opts=$(opts_of "$zzz")
"$helper" set-shortcut "$vdf" "$(id_of "$zzz")" LaunchOptions \
  "NOTPROTON_NOTHOYO_ZENLESS=1 CX_GRAPHICS_BACKEND=dxmt %command%"
fails_ok "but not on DXMT" nothoyo dx12 ready "$zzz"
"$helper" set-tool "$steam/config/config.vdf" "$(id_of "$zzz")" np-fex
fails_ok "in either" nothoyo dx12 ready "$zzz"
"$helper" set-shortcut "$vdf" "$(id_of "$zzz")" LaunchOptions \
  "NOTPROTON_NOTHOYO_ZENLESS=1 NOTPROTON_NOTHOYO_ZENLESS_XXMI=1 CX_GRAPHICS_BACKEND=dxmt %command%"
check "with XXMI Mods on it stays in DX11, so isn't switched" nothoyo dx12 ready "$zzz"
"$helper" set-shortcut "$vdf" "$(id_of "$zzz")" LaunchOptions \
  "NOTPROTON_NOTHOYO_ZENLESS=1 CX_GRAPHICS_BACKEND=dxmt %command%"
mv "$gptk" "$work/d3d11.dll"
check "with no D3DMetal for ARM64 there's nothing to switch to" nothoyo dx12 ready "$zzz"
mv "$work/d3d11.dll" "$gptk"
"$helper" set-shortcut "$vdf" "$(id_of "$zzz")" LaunchOptions "$zzz_opts"

# Repair puts changed options back, but leaves a shortcut with NotHoyo turned off alone.
"$helper" set-shortcut "$vdf" "$(id_of "$sr")" LaunchOptions "NOTPROTON_NOTHOYO_STARRAIL=1 MINE=1 %command%"
"$helper" set-shortcut "$vdf" "$(id_of "$zzz")" LaunchOptions "MINE=1 %command%"
"$helper" set-shortcut "$vdf" 3000000001 LaunchOptions "MINE=1 %command%"
nothoyo sync repair "$hyp" > /dev/null
check "repair resets Star Rail" sh -c 'case "$1" in (*MINE*) exit 1 ;; (NOTPROTON_NOTHOYO_STARRAIL=1*) exit 0 ;; esac; exit 1' - "$(opts_of "$sr")"
same "and leaves ZZZ, with NotHoyo off" "MINE=1 %command%" "$(opts_of "$zzz")"
same "and resets HoYoPlay" "$hyp_opts" "$(opts_of "$hyp/launcher.exe")"

# The Repair Shortcut button resets just its own shortcut. Its Steam restart is detached, which would
# reach the real Steam, so only the repair is checked here.
"$helper" set-shortcut "$vdf" "$(id_of "$sr")" LaunchOptions "NOTPROTON_NOTHOYO_STARRAIL=1 MINE=1 %command%"
"$helper" set-shortcut "$vdf" 3000000001 LaunchOptions "MINE=1 %command%"
nothoyo sync repair "$hyp" "$sr" > /dev/null
check "repairing one shortcut resets it" sh -c 'case "$1" in (*MINE*) exit 1 ;; esac' - "$(opts_of "$sr")"
same "and leaves HoYoPlay's alone" "MINE=1 %command%" "$(opts_of "$hyp/launcher.exe")"
"$helper" set-shortcut "$vdf" 3000000001 LaunchOptions "$hyp_opts"
# A shortcut's overlay checkbox, keyed by its appid as a signed number. Unset means on.
overlay_of() { grep -A2 "\"$(($1 - 4294967296))\"" "$config/localconfig.vdf" | tail -1 | tr -cd 0-9; }
same "with HoYoPlay's overlay off" 0 "$(overlay_of 3000000001)"
same "and Star Rail's left on" "" "$(overlay_of "$(id_of "$sr")")"
same "and its tool" np-fex "$("$helper" tool-of "$steam/config/config.vdf" "$(id_of "$zzz")")"

# Uninstalled from HoYoPlay, even with its files left behind, Star Rail's shortcut goes. ZZZ,
# with NotHoyo off, stays even though its files are gone.
sr_id=$(id_of "$sr")
registry zzz
rm "$zzz"
nothoyo sync apply "$hyp" > /dev/null
same "Star Rail's shortcut is removed" "" "$(id_of "$sr")"
check "ZZZ's stays" sh -c '"$1" shortcuts "$2" | grep -q ZenlessZoneZero' - "$helper" "$vdf"
same "and only HoYoPlay's own marker is left" hoyoplay "$(ls "$hyp/NotHoyo/installed")"
same "HoYoPlay's and the player's own shortcuts stay, and ZZZ's" "3000000001 3000000002 $(id_of "$zzz")" "$(ids)"
fails_ok "Star Rail's id is gone" sh -c 'case " $1 " in (*" $2 "*) exit 0 ;; esac; exit 1' - "$(ids)" "$sr_id"

# A game on a drive that's been unplugged keeps its shortcut.
export NOTHOYO_VOLUMES="$work/Volumes"
pp="$NOTHOYO_VOLUMES/Ext/PP/PetitPlanet.exe"
mkdir -p "$(dirname "$pp")"
touch "$pp"
ln -s "$NOTHOYO_VOLUMES/Ext" "$pfx/dosdevices/e:"
registry zzz pp
nothoyo sync apply "$hyp" > /dev/null
pp_id=$(id_of "$pp")
check "Petit Planet, on a drive, is added" test -n "$pp_id"
mv "$NOTHOYO_VOLUMES/Ext" "$work/unplugged"
nothoyo sync apply "$hyp" > /dev/null
check "its shortcut stays while the drive is unplugged" sh -c '"$1" shortcuts "$2" | grep -q "^$3	"' - "$helper" "$vdf" "$pp_id"
mv "$work/unplugged" "$NOTHOYO_VOLUMES/Ext"

# A shortcut the player removed isn't added back, until a repair.
"$helper" remove-shortcut "$vdf" "$pp_id"
check "check doesn't count a shortcut the player removed" nothoyo sync check "$hyp"
nothoyo sync apply "$hyp" > /dev/null
same "and apply doesn't add it back" "" "$(id_of "$pp")"
nothoyo sync repair "$hyp" > /dev/null
nothoyo sync apply "$hyp" > /dev/null
same "until a repair" "$pp_id" "$(id_of "$pp")"

# Uninstalled and installed again, it comes back.
registry zzz
nothoyo sync apply "$hyp" > /dev/null
"$helper" remove-shortcut "$vdf" "$pp_id" 2> /dev/null
registry zzz pp
nothoyo sync apply "$hyp" > /dev/null
same "a game installed again gets its shortcut back" "$pp_id" "$(id_of "$pp")"

# Two regions of HI3 get a shortcut each, named for its region.
for r in "Global glb_official" "SEA overseas_official"; do
  mkdir -p "$hyp/games/HI3 ${r% *}"
  touch "$hyp/games/HI3 ${r% *}/BH3.exe"
  printf '%s' "${r#* }" > "$hyp/games/HI3 ${r% *}/pkg_area_name"
done
registry zzz pp hi3g hi3s
nothoyo sync apply "$hyp" > /dev/null
check "both HI3 regions are added" test -n "$(id_of "$hyp/games/HI3 Global/BH3.exe")" -a \
  -n "$(id_of "$hyp/games/HI3 SEA/BH3.exe")"
check "one named for Europe & Americas" grep -aq "Honkai Impact 3rd (Europe & Americas)" "$vdf"
check "and one for Southeast Asia" grep -aq "Honkai Impact 3rd (Southeast Asia)" "$vdf"

# A removed CrossOver takes its tools with it. Without CrossArch, shortcuts on them go to the newest
# Rosetta 2 tool and lose their emulator option. Others, and ones with NotHoyo off, are left alone.
rm "$crossarch"
d="$steam/compatibilitytools.d"
for t in notproton-fex-2:fex notproton-fex-rosetta-2:rosetta notproton-fex-1:fex; do
  mkdir -p "$d/${t%%:*}"
  echo "${t#*:}" > "$d/${t%%:*}/flavor"
  echo "${t%%:*}" | sed 's/.*-//' > "$d/${t%%:*}/build"
  printf '#!/bin/sh\n' > "$d/${t%%:*}/run"
  chmod +x "$d/${t%%:*}/run"
done
tool_of() { "$helper" tool-of "$steam/config/config.vdf" "$1"; }
"$helper" set-tool "$steam/config/config.vdf" 3000000001 notproton-fex-0
hi3="$hyp/games/HI3 Global/BH3.exe"
"$helper" set-tool "$steam/config/config.vdf" "$(id_of "$hi3")" notproton-fex-0
"$helper" set-tool "$steam/config/config.vdf" "$(id_of "$zzz")" notproton-fex-rosetta-0
"$helper" set-tool "$steam/config/config.vdf" "$(id_of "$pp")" np-ros
fails_ok "check sees the missing tools" nothoyo sync check "$hyp"
nothoyo sync apply "$hyp" > "$work/stale.log"
same "HoYoPlay moves to the newest tool, Rosetta 2 first" notproton-fex-rosetta-2 "$(tool_of 3000000001)"
same "HI3 goes to the newest Rosetta 2 tool" notproton-fex-rosetta-2 "$(tool_of "$(id_of "$hi3")")"
fails_ok "without CrossArch in its options" sh -c 'case " $1 " in (*" CX_X86_EMULATOR="*) ;; (*) exit 1 ;; esac' - "$(opts_of "$hi3")"
same "a game on a tool that's still there keeps it" np-ros "$(tool_of "$(id_of "$pp")")"
same "and ZZZ, with NotHoyo off, is left alone" notproton-fex-rosetta-0 "$(tool_of "$(id_of "$zzz")")"
check "and it says what moved" grep -q "Honkai Impact 3rd's tool isn't installed anymore" "$work/stale.log"
check "then nothing's left to do" nothoyo sync check "$hyp"
# A tool Steam lost, as it can when it starts up just as the tool is set, is put back too.
hi3_id=$(id_of "$hi3")
/usr/bin/perl -0pi -e "s/\t*\"$hi3_id\"\s*\{[^}]*\}\s*//" "$steam/config/config.vdf"
same "a lost tool is gone" "" "$(tool_of "$hi3_id" 2> /dev/null)"
fails_ok "check sees it" nothoyo sync check "$hyp"
nothoyo sync apply "$hyp" > "$work/lost.log"
same "and puts it back" notproton-fex-rosetta-2 "$(tool_of "$hi3_id")"
check "saying so" grep -q "Honkai Impact 3rd had no tool set" "$work/lost.log"

# A game HoYoPlay moved keeps its shortcut, and with it its prefix and settings.
pp_id=$(id_of "$pp")
moved="$NOTHOYO_VOLUMES/Ext/Moved PP/PetitPlanet.exe"
mkdir -p "$(dirname "$moved")"
mv "$pp" "$moved"
registry zzz pp2 hi3g hi3s
nothoyo sync apply "$hyp" > "$work/moved.log"
check "a moved game had a shortcut to begin with" test -n "$pp_id"
same "keeps it" "$pp_id" "$(id_of "$moved")"
same "and its old path is gone" "" "$(id_of "$pp")"
check "and it says so" grep -q "Petit Planet moved to" "$work/moved.log"
check "then nothing's left to do" nothoyo sync check "$hyp"

# A shortcuts file that can't be read is left as it is, backup included.
cp "$vdf" "$work/good.vdf"
cp "$vdf.before-nothoyo-sync" "$work/backup.vdf"
head -c 40 "$work/good.vdf" > "$vdf"
fails_ok "apply with a broken shortcuts file" sh -c 'sh "$1" sync apply "$2" 2> "$3"' - "$work/bin/nothoyo" "$hyp" "$work/broken.log"
check "says why" grep -q "can't be read" "$work/broken.log"
check "and keeps the backup" cmp -s "$vdf.before-nothoyo-sync" "$work/backup.vdf"
cp "$work/good.vdf" "$vdf"

# NotHoyo notes its shortcuts, so their prefixes can be named once a shortcut is gone. A prefix
# that once started with a NotHoyo row counts too.
check "HoYoPlay's shortcut is noted" grep -q "^3000000001	" "$HOME/Library/Application Support/NotHoyo/prefixes"
hi3s_id=$(id_of "$hyp/games/HI3 SEA/BH3.exe")
mkdir -p "$steam/steamapps/compatdata/$hi3s_id"
"$helper" remove-shortcut "$vdf" "$hi3s_id"
mkdir -p "$steam/steamapps/compatdata/3999999999"
printf '=== launching (waitforexitandrun): /wine /Games/GI/GenshinImpact.exe ===\n=== NOTPROTON_NOTHOYO_GENSHIN runs nothoyo before the game ===\n' \
  > "$steam/steamapps/compatdata/3999999999/notproton-run.log"
nothoyo prefixes > "$work/prefixes.txt"
check "lists HoYoPlay's prefix, in Steam" grep -q "3000000001  HoYoPlay .*in Steam" "$work/prefixes.txt"
check "a removed shortcut's prefix, by its game" grep -q "$hi3s_id  Honkai Impact 3rd .*no shortcut uses it any more" "$work/prefixes.txt"
check "and one found by its log" grep -q "3999999999  Genshin Impact .*no shortcut uses it any more" "$work/prefixes.txt"
check "and says where to delete them" grep -q "Prefixes page in NotProton" "$work/prefixes.txt"

# Which prefixes can go to the Trash, which is a folder here.
compat="$steam/steamapps/compatdata"
mkdir -p "$work/trash" "$work/servers"
printf '#!/bin/sh\nmv "$1" "%s/trash/"\n' "$work" > "$work/trash.sh"
chmod +x "$work/trash.sh"
export NOTHOYO_WINE_SERVERS="$work/servers"
# ran <id> <exe>: a prefix whose game started with a NotHoyo row on.
ran() {
  mkdir -p "$compat/$1/pfx"
  printf '=== launching (waitforexitandrun): /wine %s ===\n=== NOTPROTON_NOTHOYO_GENSHIN runs nothoyo before the game ===\n' "$2" \
    > "$compat/$1/notproton-run.log"
}
state_of() { nothoyo prefixes rows | awk -F '\t' -v id="$1" '$1 == id { print $7 }'; }
trash() { env NOTHOYO_TRASH="$work/trash.sh" sh "$work/bin/nothoyo" prefixes trash "$@" > "$work/trash.log" 2>&1; }
ran 3999999999 /Games/GI/GenshinImpact.exe
same "a game's prefix can be removed" ok "$(state_of 3999999999)"
same "and HoYoPlay's, naming the games inside it" "ok|hoyoplay|yes|Honkai Impact 3rd" \
  "$(nothoyo prefixes rows | awk -F '\t' '$1 == 3000000001 { print $7 "|" $5 "|" $6 "|" $8 }')"
ran 3999999998 /Games/Other/Other.exe
same "but not one for a program NotHoyo doesn't know" unknown "$(state_of 3999999998)"
ran 12345 /Games/GI/GenshinImpact.exe
same "nor a Steam game's" unknown "$(state_of 12345)"
ran 3999999995 "$compat/3999999995/pfx/drive_c/GenshinImpact.exe"
same "nor one with its own game inside" unknown "$(state_of 3999999995)"
mkdir -p "$compat/3999999997/pfx"
same "one that never ran with NotHoyo isn't listed" "" "$(state_of 3999999997)"
fails_ok "or removed by id" trash 3999999997
mkdir -p "$work/elsewhere/pfx"
ln -s "$work/elsewhere" "$compat/3999999996"
printf '3999999996\t/Games/GI/GenshinImpact.exe\n' >> "$HOME/Library/Application Support/NotHoyo/prefixes"
same "nor can a link to another folder" unknown "$(state_of 3999999996)"
rm "${compat:?}/3999999996"
"$helper" add-shortcut "$vdf" 3000000009 Tool "$compat/3999999999/pfx/drive_c/Tool.exe" "$compat/3999999999" "%command%"
same "nor one that another shortcut has a program in" shared "$(state_of 3999999999)"
fails_ok "even by id" trash 3999999999
"$helper" remove-shortcut "$vdf" 3000000009
cp "$vdf" "$work/good.vdf"
printf 'broken' > "$vdf"
same "nor any while Steam's shortcuts can't be read" unreadable "$(state_of 3999999999)"
fails_ok "even by id" trash 3999999999
cp "$work/good.vdf" "$vdf"
# hold <id>: keeps a prefix's Wine server lock open, as a running game does.
hold() {
  lock_dir="$work/servers/server-$(stat -f '%d %i' "$compat/$1/pfx" | awk '{ printf "%x-%x", $1, $2 }')"
  mkdir -p "$lock_dir"
  exec 9> "$lock_dir/lock"
}
hold 3999999999
same "nor one that's running" running "$(state_of 3999999999)"
fails_ok "even by id" trash 3999999999
exec 9>&-
same "until it stops" ok "$(state_of 3999999999)"
hi3_id=$(id_of "$hi3")
mkdir -p "$compat/$hi3_id/pfx"
hold "$hi3_id"
same "nor HoYoPlay's while a game inside it runs" running "$(state_of 3000000001)"
fails_ok "even by id" trash 3000000001
exec 9>&-
fails_ok "nothing goes while Steam is open" env NOTHOYO_STEAM_OPEN=1 NOTHOYO_TRASH="$work/trash.sh" sh "$work/bin/nothoyo" prefixes trash 3999999999
for bad in "" . .. / "3999999999/pfx" "../compatdata" 0; do
  fails_ok "\"$bad\" isn't a prefix" trash "$bad"
done
same "so nothing has reached the Trash" "" "$(ls "$work/trash")"
fails_ok "a Trash that fails is reported" nothoyo prefixes trash --shortcuts "$hi3_id"
check "and the prefix stays" test -d "$compat/$hi3_id/pfx"
check "with its shortcut" sh -c '"$1" shortcuts "$2" | cut -f1 | grep -qx "$3"' - "$helper" "$vdf" "$hi3_id"
check "a removable one" trash 3999999999
same "goes to the Trash on its own" 3999999999 "$(ls "$work/trash")"
check "with everything in it" test -d "$work/trash/3999999999/pfx"
check "leaving the others" test -d "$compat/3999999998/pfx" -a -f "$hyp/launcher.exe"
check "and Steam's shortcuts" cmp -s "$vdf" "$work/good.vdf"
rm -r "${compat:?}/12345" "${compat:?}/3999999998" "${compat:?}/3999999997" "${compat:?}/3999999995" "${compat:?}/${hi3_id:?}"
mv "$work/trash/3999999999" "$compat/"

# The logs zip, with Finder's reveal stubbed out.
mkdir -p "$work/fakebin" "$HOME/Desktop" "$(dirname "$pfx")/pfx/drive_c/users/me/AppData/Local/NotHoyo" \
  "$HOME/Library/Logs/NotHoyo"
printf '#!/bin/sh\n' > "$work/fakebin/open"
chmod +x "$work/fakebin/open"
mkdir -p "$steam/userdata/12345678"
printf 'hello\n%s/Library 12345678 76561197972611406 Z:\\Users\\%s\\x\n' "$HOME" "$(basename "$HOME")" \
  > "$pfx/drive_c/users/me/AppData/Local/NotHoyo/nothoyo.log"
echo synced > "$HOME/Library/Logs/NotHoyo/nothoyo-sync.log"
echo dispatch > "$HOME/Library/Logs/NotHoyo/nothoyo-block.log"
echo installed > "$HOME/Library/Logs/NotHoyo/nothoyo-install.log"
mkdir -p "$steam/config"
printf '"users"\n{\n\t"76561197972611406"\n\t{\n\t\t"AccountName"\t\t"secretlogin"\n\t\t"PersonaName"\t\t"Shown Name"\n\t}\n}\n' \
  > "$steam/config/loginusers.vdf"
printf 'SteamUser=secretlogin\nSteamAppUser=secretlogin\nfriend Shown Name, by SECRETLOGIN\n' \
  > "$(dirname "$pfx")/notproton-run.log"
PATH="$work/fakebin:$PATH" sh "$work/bin/nothoyo" logs > /dev/null
zip=$(ls "$HOME/Desktop/"*.zip 2> /dev/null | head -n 1)
check "logs makes a zip on the Desktop" test -f "$zip"
same "with each prefix's log, and the install, sync, block and XXMI logs" "NotHoyo logs/3000000001 launcher nothoyo.log
NotHoyo logs/3000000001 launcher notproton-run.log
NotHoyo logs/nothoyo-block.log
NotHoyo logs/nothoyo-install.log
NotHoyo logs/nothoyo-sync.log
NotHoyo logs/nothoyo-xxmi.log" "$(unzip -Z1 "$zip" 2> /dev/null | grep '\.log$' | sort)"
check "and the About list" sh -c 'unzip -Z1 "$1" | grep -qx "NotHoyo logs/about.txt"' - "$zip"
check "with each shortcut's launch options" sh -c 'unzip -p "$1" "NotHoyo logs/about.txt" | grep -q "^  Launch options | "' - "$zip"
check "and which Mac it ran on" sh -c 'unzip -p "$1" "NotHoyo logs/system.txt" | grep -q "^Chip: ."' - "$zip"
# shellcheck disable=SC2088
same "with the Mac account's name and Steam's numbers left out" \
  "~/Library steam-user steam-user Z:\\Users\\you\\x" \
  "$(unzip -p "$zip" "NotHoyo logs/3000000001 launcher nothoyo.log" | sed -n 2p)"
same "and the Steam sign-in and display names too" "SteamUser=steam-user
SteamAppUser=steam-user
friend steam-user, by steam-user" "$(unzip -p "$zip" "NotHoyo logs/3000000001 launcher notproton-run.log")"
rm -f "$steam/config/loginusers.vdf"

# Games and HoYoPlay take CrossArch, then Rosetta 2, then FEX, newest build first.
registry sr zzz pp2 hi3g hi3s
nothoyo sync apply "$hyp" > /dev/null
same "Star Rail without CrossArch takes the newest Rosetta 2 tool" notproton-fex-rosetta-2 "$(tool_of "$(id_of "$sr")")"
export NOTHOYO_ROSETTA=0
nothoyo sync repair "$hyp" > /dev/null 2>&1
same "or FEX without Rosetta 2" notproton-fex-2 "$(tool_of "$(id_of "$sr")")"
check "set to FEX in its options" sh -c 'case " $1 " in (*" CX_X86_EMULATOR=fex "*) ;; (*) exit 1 ;; esac' - "$(opts_of "$sr")"
export NOTHOYO_ROSETTA=1
lib2="$HOME/Library/Application Support/notproton/runners/crossover-2/CrossOver/lib"
mkdir -p "$lib2/apple_crossarchitecture/wine/aarch64-windows"
touch "$lib2/apple_crossarchitecture/wine/aarch64-windows/libcrossarchitecture.dll"
"$helper" set-tool "$steam/config/config.vdf" 0 notproton-fex-1
nothoyo sync repair "$hyp" > /dev/null 2>&1
same "CrossArch wins over the player's default without it" notproton-fex-2 "$(tool_of "$(id_of "$sr")")"
same "and so does HoYoPlay" notproton-fex-2 "$(tool_of 3000000001)"

finish
