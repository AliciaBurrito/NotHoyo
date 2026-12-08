#!/bin/sh
# Runs a Windows program in a prefix with the newest runner NotProton has installed, on Rosetta 2.
# The default wrapper for tests/run.sh. Set NOTHOYO_RUNNER to a runner's CrossOver folder to
# pick another.
#
#   tests/wine.sh <prefix> <exe> [args]
#   tests/wine.sh --runner    prints the runner's folder

r=${NOTHOYO_RUNNER:-}
if [ -z "$r" ]; then
  for dir in "$HOME/Library/Application Support/notproton/runners"/*/CrossOver; do
    [ -x "$dir/lib/wine/x86_64-unix/wine" ] && r=$dir
  done
fi
[ -n "$r" ] || { echo "No NotProton runner found. Set NOTHOYO_RUNNER." >&2; exit 1; }
[ "$1" = --runner ] && { echo "$r"; exit 0; }

pfx=$1
shift

exec env -u NoDefaultCurrentDirectoryInExePath WINEPREFIX="$pfx" CX_ROOT="$r" WINESERVER="$r/bin/wineserver-x86" WINEDEBUG=-all \
  WINEDLLPATH="$r/lib/wine/x86_64-windows:$r/lib/wine/x86_64-unix" \
  "$r/lib/wine/x86_64-unix/wine" "$@"
