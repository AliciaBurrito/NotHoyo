#!/bin/sh
# Checks nothoyo-steam's edits to shortcuts.vdf and config.vdf against files it builds itself, so
# nothing here touches Steam.
set -u
suite=steam
. "$(dirname "$0")/lib.sh"
steam=$(steam_helper checked)

mkdir -p "$work/games/A" "$work/games/B" "$work/games/C"
touch "$work/games/A/a.exe" "$work/games/B/b.exe" "$work/games/C/c.exe"

# Three shortcuts, then the same file built without the middle one.
add() { "$steam" add-shortcut "$1" "$2" "Game $3" "$work/games/$3/$(echo "$3" | tr ABC abc).exe" "$work/games/$3" "OPT_$3=1 %command%"; }
three=$work/three.vdf
check "add to a missing file" add "$three" 3000000001 A
add "$three" 3000000002 B
add "$three" 3000000003 C
two=$work/two.vdf
add "$two" 3000000001 A
add "$two" 3000000003 C

same "shortcuts lists each one" "3000000001	$work/games/A/a.exe	OPT_A=1 %command%
3000000002	$work/games/B/b.exe	OPT_B=1 %command%
3000000003	$work/games/C/c.exe	OPT_C=1 %command%" "$("$steam" shortcuts "$three")"

cp "$three" "$work/removed.vdf"
check "remove a shortcut" "$steam" remove-shortcut "$work/removed.vdf" 3000000002
check "removing renumbers the rest as Steam does" cmp -s "$work/removed.vdf" "$two"
cp "$two" "$work/before.vdf"
fails_ok "removing one that isn't there fails" "$steam" remove-shortcut "$two" 3000000002
check "and leaves the file alone" cmp -s "$two" "$work/before.vdf"

# One field changed and changed back is the file it started as.
cp "$three" "$work/set.vdf"
check "set launch options" "$steam" set-shortcut "$work/set.vdf" 3000000002 LaunchOptions "NEW=1 %command%"
same "the new options are read back" "3000000002	$work/games/B/b.exe	NEW=1 %command%" \
  "$("$steam" shortcuts "$work/set.vdf" | sed -n 2p)"
"$steam" set-shortcut "$work/set.vdf" 3000000002 LaunchOptions "OPT_B=1 %command%"
check "setting them back gives the same file" cmp -s "$work/set.vdf" "$three"
fails_ok "setting a shortcut that isn't there fails" "$steam" set-shortcut "$work/set.vdf" 1 LaunchOptions x

# The overlay checkbox lives in localconfig.vdf, keyed by the appid as a signed number.
printf '"UserLocalConfigStore"\n{\n\t"apps"\n\t{\n\t\t"-1"\n\t\t{\n\t\t\t"Other"\t\t"1"\n\t\t}\n\t}\n}\n' > "$work/lc.vdf"
check "turn a shortcut's overlay off" "$steam" set-overlay "$work/lc.vdf" 4294967295 off
same "it goes in the app's own entry, kept next to its other settings" \
  "$(printf '"UserLocalConfigStore"\n{\n\t"apps"\n\t{\n\t\t"-1"\n\t\t{\n\t\t\t"OverlayAppEnable"\t\t"0"\n\t\t\t"Other"\t\t"1"\n\t\t}\n\t}\n}')" \
  "$(cat "$work/lc.vdf")"
cp "$work/lc.vdf" "$work/lc-before.vdf"
"$steam" set-overlay "$work/lc.vdf" 4294967295 off
check "doing it again changes nothing" cmp -s "$work/lc.vdf" "$work/lc-before.vdf"
"$steam" set-overlay "$work/lc.vdf" 2214353066 off
same "a new app gets its own entry" '"OverlayAppEnable""0"' "$(grep -A2 '"-2080614230"' "$work/lc.vdf" | tail -1 | tr -d '\t')"
printf '"UserLocalConfigStore"\n{\n\t"friends"\n\t{\n\t}\n}\n' > "$work/lc.vdf"
"$steam" set-overlay "$work/lc.vdf" 2214353066 on
same "and a file without apps gets one" \
  "$(printf '"UserLocalConfigStore"\n{\n\t"friends"\n\t{\n\t}\n\t"apps"\n\t{\n\t\t"-2080614230"\n\t\t{\n\t\t\t"OverlayAppEnable"\t\t"1"\n\t\t}\n\t}\n}')" \
  "$(cat "$work/lc.vdf")"
fails_ok "it only takes on or off" sh -c '"$1" set-overlay "$2" 2214353066 0 2> /dev/null' - "$steam" "$work/lc.vdf"

# Tabs and line breaks in options would break the columns.
"$steam" set-shortcut "$work/set.vdf" 3000000001 LaunchOptions "A=1	B=2
%command%"
same "tabs and line breaks list as spaces" "3000000001	$work/games/A/a.exe	A=1 B=2 %command%" \
  "$("$steam" shortcuts "$work/set.vdf" | sed -n 1p)"

same "find a shortcut by name, any case" 3000000003 "$("$steam" find-shortcut "$three" "game c")"
fails_ok "a name that isn't there" "$steam" find-shortcut "$three" "Game D"

# Steam's id for a shortcut is the appid on top, then the shortcut type. The exe can be
# spelled another way.
ln -s "$work/games" "$work/link"
same "game id through another path" "$(echo "3000000002 * 4294967296 + 33554432" | bc)" \
  "$("$steam" game-id "$three" "$work/link/B/b.exe")"
fails_ok "game id for an exe without a shortcut" "$steam" game-id "$three" "$work/three.vdf"

# The id comes from a CRC-32 of the quoted exe and the name, with the top bit set. It names the
# game's prefix, so it mustn't change between versions.
want=$(python3 -c 'import sys, zlib; print(zlib.crc32(("\"%s\"%s" % (sys.argv[1], sys.argv[2])).encode()) | 0x80000000)' \
  "/x/StarRail.exe" "Honkai: Star Rail")
same "shortcut id" "$want" "$("$steam" shortcut-id "/x/StarRail.exe" "Honkai: Star Rail")"

# A file cut short is refused, and left as it was.
size=$(wc -c < "$three")
head -c $((size - 3)) "$three" > "$work/cut.vdf"
cp "$work/cut.vdf" "$work/cut-before.vdf"
fails_ok "a cut-short file isn't listed" sh -c '"$1" shortcuts "$2" 2> /dev/null' - "$steam" "$work/cut.vdf"
fails_ok "or edited" sh -c '"$1" set-shortcut "$2" 3000000001 LaunchOptions x 2> /dev/null' - "$steam" "$work/cut.vdf"
fails_ok "or added to" sh -c '"$1" add-shortcut "$2" 5 n /x /y o 2> /dev/null' - "$steam" "$work/cut.vdf"
check "and stays as it was" cmp -s "$work/cut.vdf" "$work/cut-before.vdf"

# One that's there but can't be read isn't taken for a missing one, which would start it empty.
cp "$three" "$work/locked.vdf"
chmod 000 "$work/locked.vdf"
fails_ok "a shortcuts file that can't be read isn't added to" \
  sh -c '"$1" add-shortcut "$2" 5 n /x /y o 2> /dev/null' - "$steam" "$work/locked.vdf"
chmod 644 "$work/locked.vdf"
check "and keeps every shortcut" cmp -s "$work/locked.vdf" "$three"
rm -f "$work/new.vdf"
check "while a missing one is made" sh -c '"$1" add-shortcut "$2" 5 n /x /y o && "$1" shortcuts "$2" | grep -q "^5	/x	o"' \
  - "$steam" "$work/new.vdf"

# config.vdf, as Steam writes it.
cat > "$work/config.vdf" <<'EOF'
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
					"0"
					{
						"name"		"np-fex"
						"config"		""
						"priority"		"75"
					}
					"3000000001"
					{
						"name"		"np-old"
						"config"		""
						"priority"		"250"
					}
				}
				"Other"		"kept"
			}
		}
	}
}
EOF
cp "$work/config.vdf" "$work/config-before.vdf"

same "default tool" np-fex "$("$steam" default-tool "$work/config.vdf")"
same "a shortcut's tool" np-old "$("$steam" tool-of "$work/config.vdf" 3000000001)"
fails_ok "a shortcut without a tool" "$steam" tool-of "$work/config.vdf" 3000000002

check "set a new shortcut's tool" "$steam" set-tool "$work/config.vdf" 3000000002 np-ros
same "and read it back" np-ros "$("$steam" tool-of "$work/config.vdf" 3000000002)"
same "only lines were added" "" "$(diff "$work/config-before.vdf" "$work/config.vdf" | grep '^<')"
check "replace a shortcut's tool" "$steam" set-tool "$work/config.vdf" 3000000001 np-ros
same "and read it back" np-ros "$("$steam" tool-of "$work/config.vdf" 3000000001)"
same "without a second entry" 1 "$(grep -c '"3000000001"' "$work/config.vdf")"
same "the default is untouched" np-fex "$("$steam" default-tool "$work/config.vdf")"
check "and so is the rest" grep -q '"Other"		"kept"' "$work/config.vdf"

# Setting the same tool twice gives the same file as setting it once.
cp "$work/config-before.vdf" "$work/once.vdf"
"$steam" set-tool "$work/once.vdf" 3000000002 np-ros
cp "$work/once.vdf" "$work/twice.vdf"
"$steam" set-tool "$work/twice.vdf" 3000000002 np-ros
check "setting a tool again changes nothing" cmp -s "$work/once.vdf" "$work/twice.vdf"

# A Steam that's never had a tool picked gets its tool settings made.
printf '"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"Other"\t\t"1"\n\t\t\t}\n\t\t}\n\t}\n}\n' > "$work/fresh.vdf"
check "set a tool with no tool settings yet" "$steam" set-tool "$work/fresh.vdf" 3000000002 np-ros
same "and read it back" np-ros "$("$steam" tool-of "$work/fresh.vdf" 3000000002)"
check "keeping the rest" grep -q '"Other"' "$work/fresh.vdf"

printf '"InstallConfigStore"\n{\n}\n' > "$work/bare.vdf"
fails_ok "a config.vdf without Steam's settings" sh -c '"$1" set-tool "$2" 1 np 2> /dev/null' - "$steam" "$work/bare.vdf"

# Files cut short, as a full disk or a crash could leave them, must be refused and left alone. It tries
# every length through the first entry, then a sample of the rest. Bad memory shows up in the sanitizer.
n=$(wc -c < "$three" | tr -d ' ')
untouched=yes
len=1
while [ "$len" -lt "$n" ]; do
  if [ "$len" -le 300 ] || [ "$len" -ge $((n - 16)) ] || [ $((len % 13)) = 0 ]; then
    head -c "$len" "$three" > "$work/cut.vdf"
    cp "$work/cut.vdf" "$work/cut-before.vdf"
    "$steam" shortcuts "$work/cut.vdf" > /dev/null 2>&1
    "$steam" set-shortcut "$work/cut.vdf" 3000000002 LaunchOptions X > /dev/null 2>&1 && untouched=no
    cmp -s "$work/cut.vdf" "$work/cut-before.vdf" || untouched=no
  fi
  len=$((len + 1))
done
same "a cut shortcuts.vdf is never rewritten" yes "$untouched"

printf '"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"CompatToolMapping"\n\t\t\t\t{\n\t\t\t\t\t"0"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"np"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' > "$work/full-config.vdf"
printf '"UserLocalConfigStore"\n{\n\t"apps"\n\t{\n\t\t"-1"\n\t\t{\n\t\t\t"OverlayAppEnable"\t\t"1"\n\t\t}\n\t}\n}\n' > "$work/full-local.vdf"
for f in config local; do
  n=$(wc -c < "$work/full-$f.vdf" | tr -d ' ')
  len=1
  while [ "$len" -lt "$n" ]; do
    head -c "$len" "$work/full-$f.vdf" > "$work/cut.vdf"
    if [ "$f" = config ]; then
      "$steam" tool-of "$work/cut.vdf" 0
      "$steam" set-tool "$work/cut.vdf" 3000000001 np2
    else
      "$steam" set-overlay "$work/cut.vdf" 4294967295 off
    fi > /dev/null 2>&1
    len=$((len + 1))
  done
done

finish
