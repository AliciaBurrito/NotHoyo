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

for arch in aarch64 x86_64; do
  lib="$cx/lib/$arch"
  [ -d "$lib/gstreamer-1.0" ] || continue
  case $arch in (aarch64) a=arm64 ;; (*) a=x86_64 ;; esac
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

[ $fail -eq 0 ] && echo "All good."
exit $fail
