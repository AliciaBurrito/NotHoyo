#!/bin/sh
# Checks a release before it's tagged: the zip, what the binaries are built for, and the installer's
# pinned downloads. Uses the network, so it isn't in make test. A tag has to match VERSION.
set -u
suite=release
. "$(dirname "$0")/lib.sh"
export NOTHOYO_TEST_NETWORK=1

make -C "$root" -s dist > /dev/null || exit 1
dist=$root/build/dist
version=$(cat "$root/VERSION")
if [ -n "${1-}" ]; then
  same "VERSION matches the tag" "${1#v}" "$version"
else
  echo "VERSION is $version, so the tag will be v$version"
fi

# Exactly these files, with every translation the repo has.
{
  printf '%s\n' Install-NotHoyo.command nothoyo.sh plugins/nothoyo.conf plugins/nothoyo/VERSION \
    plugins/nothoyo/gstreamer/libgstnothoyo.dylib plugins/nothoyo/nothoyo plugins/nothoyo/nothoyo-steam \
    plugins/nothoyo/nothoyo.exe plugins/nothoyo/nothoyo_block.dylib plugins/nothoyo/nothoyo_hook.dll
  for f in "$root"/plugin/translations/nothoyo/*.lang "$root"/plugin/translations/nothoyo/*.po; do
    echo "plugins/translations/nothoyo/${f##*/}"
  done
} | sed 's|^|NotHoyo/|' | sort > "$work/want"
unzip -Z1 "$dist/NotHoyo.zip" | grep -v '/$' | sort > "$work/have"
check "the zip has exactly the files it should" cmp -s "$work/want" "$work/have"
cmp -s "$work/want" "$work/have" || diff "$work/want" "$work/have"
check "and the installer next to it is the same one" cmp -s "$dist/nothoyo.sh" "$dist/NotHoyo/nothoyo.sh"
# Without a key, this release couldn't check the updates after it. make release-key makes one.
check "tools/nothoyo has a release key for updates" \
  grep -Eq '^release_keys="[A-Za-z0-9+/=]{100,}' "$root/tools/nothoyo"

p=$dist/NotHoyo/plugins/nothoyo
for f in nothoyo-steam nothoyo_block.dylib gstreamer/libgstnothoyo.dylib; do
  same "${f##*/} runs on Apple silicon and Intel" "x86_64 arm64" "$(lipo -archs "$p/$f")"
done
for f in nothoyo.exe nothoyo_hook.dll; do
  check "$f is 64-bit Windows" sh -c 'file "$1" | grep -q "PE32+ .*x86-64"' - "$p/$f"
done
# A path from the build Mac would give away whose Mac it was.
for f in nothoyo-steam nothoyo_block.dylib gstreamer/libgstnothoyo.dylib nothoyo.exe nothoyo_hook.dll; do
  check "${f##*/} has no paths from this Mac" sh -c '! strings -a "$1" | grep -q "/Users/"' - "$p/$f"
done

# The pinned patch is still there, unchanged, and both HoYoPlay setups still download.
pin() { sed -n "s|^$1=||p" "$root/nothoyo.sh"; }
same "the patch version matches its link" "$(sed -n 's/^patch_version=//p' "$root/nothoyo.sh")" \
  "$(pin patch_zip | sed -n 's|.*/download/\([^/]*\)/patch.zip$|\1|p')"
curl -fsSL --max-time 60 "$(pin patch_zip)" -o "$work/patch.zip"
same "the pinned patch matches its SHA-256" "$(pin patch_sha256)" \
  "$(shasum -a 256 "$work/patch.zip" 2> /dev/null | cut -d' ' -f1)"
for v in hoyoplay_setup_url hoyoplay_setup_cn_url; do
  # The first two bytes are enough to tell a Windows program from an error page.
  url=$(sed -n "s|^$v=.* \(https://[^)]*\))\$|\1|p" "$root/tools/nothoyo")
  head=$(curl -fsL --max-time 30 -r 0-1 "$url" 2> /dev/null | head -c 2)
  same "$v still gives a Windows program" MZ "$head"
done

finish
