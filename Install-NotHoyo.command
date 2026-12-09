#!/bin/sh
# Double-click to run nothoyo.sh in Terminal. The window stays open at the end so the output can be read.

clear 2> /dev/null
here=$(cd "$(dirname "$0")" && pwd)
nothoyo="$here/plugins/nothoyo/nothoyo"

sh "$here/nothoyo.sh"

echo
sh "$nothoyo" text "Press Return to finish. You can then close this window." 2> /dev/null \
  || echo "Press Return to finish. You can then close this window."
read -r _ < /dev/tty 2> /dev/null
exit 0
