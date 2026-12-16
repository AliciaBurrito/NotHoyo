#!/bin/sh
# Runs tests/gst.c against a runner's GStreamer: the one given, NOTHOYO_RUNNER, or NotProton's newest.
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
cx=${1:-$(sh "$here/tests/wine.sh" --runner)}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

make -C "$here" -s build/libgstnothoyo.dylib
mkdir -p "$work/plugins"
cp "$here/build/libgstnothoyo.dylib" "$work/plugins/"
fail=0
ran=0

# CrossOver 27 keeps GStreamer in lib/<arch>, and 26 in lib64.
for dir in lib/aarch64 lib/x86_64 lib64; do
  lib="$cx/$dir"
  [ -d "$lib/gstreamer-1.0" ] || continue
  case $dir in (lib/aarch64) arch=aarch64 a=arm64 ;; (*) arch=x86_64 a=x86_64 ;; esac
  ran=$((ran + 1))
  echo "== $arch"
  # pkg-config's flags are meant to split into separate words.
  # shellcheck disable=SC2046
  clang -O1 -arch $a -I"$here/build/gst-include" $(pkg-config --cflags-only-I glib-2.0) \
    -o "$work/gst-$arch" "$here/tests/gst.c" \
    -L"$lib" -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0
  DYLD_LIBRARY_PATH="$lib" GST_REGISTRY_FORK=no GST_PLUGIN_SYSTEM_PATH="$lib/gstreamer-1.0" \
    GST_PLUGIN_PATH="$work/plugins" GST_REGISTRY="$work/registry.$arch.bin" \
    "$work/gst-$arch" "$here/tests/gst.h264" || fail=1
done

[ $ran -gt 0 ] || { echo "No GStreamer found in $cx." >&2; exit 1; }
[ $fail -eq 0 ] && echo "All good."
exit $fail
