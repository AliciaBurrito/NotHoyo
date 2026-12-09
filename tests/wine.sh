#!/bin/sh
# Runs a Windows program in a prefix with NotProton's newest runner, on Rosetta 2, for tests/run.sh.
# NOTHOYO_RUNNER picks another runner and NOTHOYO_INSERT a library to load. --runner prints its folder.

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

# env is one of macOS's own programs, so a library to insert has to be one of its arguments.
exec env -u NoDefaultCurrentDirectoryInExePath ${NOTHOYO_INSERT:+DYLD_INSERT_LIBRARIES="$NOTHOYO_INSERT"} WINEPREFIX="$pfx" CX_ROOT="$r" WINESERVER="$r/bin/wineserver-x86" WINEDEBUG=-all \
  WINEDLLPATH="$r/lib/wine/x86_64-windows:$r/lib/wine/x86_64-unix" \
  "$r/lib/wine/x86_64-unix/wine" "$@"
