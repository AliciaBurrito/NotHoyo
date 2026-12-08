#!/bin/sh
# Installs the real China HoYoPlay with install.sh --cn, under Wine in a made-up home with a
# made-up Steam, and checks that NotHoyo finds everything it needs in it. HoYoPlay's setup has no
# silent mode, so click its install button when its window opens.
#
#   tests/cn.sh [setup exe]
#
# The setup is downloaded to build/cn-setup the first time, unless one is given. RUNNER as for
# tests/wine.sh. It leaves the real Steam, /etc/hosts and your home folder alone.
set -u
suite=cn
. "$(dirname "$0")/lib.sh"

needs_full_build
make -C "$root" -s dist > /dev/null || exit 1
release="$root/build/dist/NotHoyo"
runner=$(NOTHOYO_RUNNER="${RUNNER:-}" sh "$root/tests/wine.sh" --runner) || exit 1

cn_setup=${1:-$root/build/cn-setup/miHoYoLauncher.exe}
if [ ! -f "$cn_setup" ]; then
  echo "Downloading China's HoYoPlay setup..."
  mkdir -p "$(dirname "$cn_setup")"
  curl -fL --connect-timeout 60 -o "$cn_setup.part" https://hyp-webstatic.mihoyo.com/hyp-client/miHoYoLauncher_1.20.exe \
    && mv "$cn_setup.part" "$cn_setup" || { echo "couldn't download it" >&2; exit 1; }
fi
cn_setup=$(cd "$(dirname "$cn_setup")" && pwd -P)/$(basename "$cn_setup")

# A home with NotProton, the analytics servers already blocked in a hosts file of our own, and
# Steam closed.
home="$work/home"
support="$home/Library/Application Support"
mkdir -p "$support/notproton" "$work/fakebin"
echo 1.3.0 > "$support/notproton/dylib.version"
touch "$work/hosts"
export NOTHOYO_HOSTS_FILE="$work/hosts" NOTHOYO_HOSTS_AS=sh
sh "$root/tools/nothoyo" hosts block
printf '#!/bin/sh\nexit 1\n' > "$work/fakebin/pgrep"
printf '#!/bin/sh\n' > "$work/fakebin/osascript"
chmod +x "$work/fakebin/pgrep" "$work/fakebin/osascript"

mkdir -p "$work/patch"
for f in jadeite.exe launcher_payload.dll game_payload.dll LICENSE.txt; do echo "$f" > "$work/patch/$f"; done
(cd "$work/patch" && ditto -c -k --norsrc --noextattr . "$work/patch.zip")
sha=$(shasum -a 256 "$work/patch.zip" | cut -d' ' -f1)

steam="$support/Steam"
user=12345
config="$steam/userdata/$user/config"
tool="$steam/compatibilitytools.d/notproton-fex-rosetta-1"
mkdir -p "$config" "$steam/config" "$tool"
printf '"users"\n{\n\t"%s"\n\t{\n\t\t"MostRecent"\t\t"1"\n\t}\n}\n' $((76561197960265728 + user)) \
  > "$steam/config/loginusers.vdf"
printf '"InstallConfigStore"\n{\n\t"CompatToolMapping"\n\t{\n\t}\n}\n' > "$steam/config/config.vdf"
echo rosetta > "$tool/flavor"
echo 1 > "$tool/build"
# The tool runs the setup with the test runner and waits for everything it started, as it does
# under Steam. Stopping it stops the prefix's Wine.
cat > "$tool/run" << EOF
#!/bin/sh
pfx="\$STEAM_COMPAT_DATA_PATH/pfx"
mkdir -p "\$pfx"
stop() { WINEPREFIX="\$pfx" "$runner/bin/wineserver-x86" -k; exit 0; }
trap stop TERM INT
NOTHOYO_RUNNER="$runner" sh "$root/tests/wine.sh" "\$pfx" "\$2" &
wait \$!
WINEPREFIX="\$pfx" "$runner/bin/wineserver-x86" -w &
wait \$!
EOF
chmod +x "$tool/run"

installer() {
  HOME="$home" PATH="$work/fakebin:$PATH" NOTHOYO_PATCH_ZIP="file://$work/patch.zip" \
    NOTHOYO_PATCH_SHA256="$sha" NOTHOYO_HOYOPLAY_SETUP_CN="file://$cn_setup" \
    sh "$release/install.sh" "$@" < /dev/null > "$work/out" 2>&1
}

echo "HoYoPlay's setup will open in a minute or two. Click its install button, then wait."
check "install China's HoYoPlay" installer --yes --cn
check "the installer saw it finish" grep -q "HoYoPlay is installed." "$work/out"
grep -q "HoYoPlay is installed." "$work/out" || { sed 's/^/  /' "$work/out"; finish; }

prefix=$(find "$steam/steamapps/compatdata" -mindepth 1 -maxdepth 1 -type d | head -n 1)
pfx="$prefix/pfx"
# Wine writes the registry out a moment after it changes.
WINEPREFIX="$pfx" "$runner/bin/wineserver-x86" -k 2> /dev/null
check "HoYoPlay's registry is China's" grep -q '^\[Software\\\\miHoYo\\\\HYP\\\\1_1\]' "$pfx/user.reg"
dir=$(awk '
  /^\[/ { hyp = ($0 ~ /^\[Software\\\\miHoYo\\\\HYP\\\\1_1\]/); next }
  hyp && /^"InstallPath"="/ { v = $0; sub(/^"InstallPath"="/, "", v); sub(/"$/, "", v); print v; exit }
' "$pfx/user.reg" | sed 's|\\\\|/|g; s|^[Cc]:|'"$pfx/drive_c"'|')
check "saying where it went" test -n "$dir"
check "launcher.exe is there" test -f "$dir/launcher.exe"
check "next to config.ini, as nothoyo.exe looks for" test -f "$dir/config.ini"
check "and a version folder with HYP.exe" sh -c 'ls "$1"/*/HYP.exe > /dev/null 2>&1' - "$dir"

shortcut=$("$root/build/nothoyo-steam" shortcuts "$config/shortcuts.vdf" | awk -F '\t' '$2 ~ /launcher\.exe/')
check "Steam has a HoYoPlay shortcut" test -n "$shortcut"
same "pointing at China's launcher.exe" "$dir/launcher.exe" \
  "$(printf '%s\n' "$shortcut" | cut -f2 | tr -d '"')"
same "on the player's tool" notproton-fex-rosetta-1 \
  "$("$root/build/nothoyo-steam" tool-of "$steam/config/config.vdf" "$(printf '%s\n' "$shortcut" | cut -f1)")"

# The installer closes HoYoPlay as soon as it's up, which can be before its web storage exists,
# so it's opened again until it does.
store() { ls -d "$pfx"/drive_c/users/*/AppData/Roaming/miHoYo/HYP/1_1/fedata/"Local Storage"/leveldb/CURRENT 2> /dev/null | head -n 1; }
NOTHOYO_RUNNER="$runner" sh "$root/tests/wine.sh" "$pfx" "$dir/launcher.exe" > /dev/null 2>&1 &
i=0
while [ -z "$(store)" ] && [ "$i" -lt 120 ]; do i=$((i + 1)); sleep 1; done
sleep 5
WINEPREFIX="$pfx" "$runner/bin/wineserver-x86" -k 2> /dev/null
wait
db=$(store)
check "HoYoPlay's web storage is where NotHoyo looks" test -n "$db"
db=${db%/CURRENT}
"$root/build/nothoyo-steam" dx12-choice "$db" > /dev/null 2>&1
check "and NotHoyo can read it" test -n "$db" -a $? -le 1

check "running the installer again" installer --yes
check "finds China's HoYoPlay as installed" grep -q "HoYoPlay is installed in $dir" "$work/out"

finish
