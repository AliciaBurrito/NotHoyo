#!/bin/sh
# Checks `nothoyo hosts` on a copy of a hosts file, run as you rather than as root.
set -u
suite=hosts
. "$(dirname "$0")/lib.sh"

hosts="$work/hosts"
export NOTHOYO_HOSTS_FILE="$hosts" NOTHOYO_HOSTS_AS=sh
nothoyo() { sh "$root/tools/nothoyo" "$@"; }

# No final newline, as some editors leave it.
printf '127.0.0.1\tlocalhost\n::1 localhost\n# mine\n10.0.0.1 nas' > "$hosts"
cp "$hosts" "$work/original"

fails_ok "not blocked yet" nothoyo hosts check
check "block" nothoyo hosts block
check "blocked" nothoyo hosts check
same "the last line of the file is kept whole" "10.0.0.1 nas" "$(grep nas "$hosts")"
cp "$hosts" "$work/once"
nothoyo hosts block
check "blocking again doesn't add a second block" cmp -s "$hosts" "$work/once"

check "unblock" nothoyo hosts unblock
fails_ok "not blocked any more" nothoyo hosts check
same "the rest of the file is as it was" "$(cat "$work/original")" "$(cat "$hosts")"

# Someone else's lines count too, but only ones that send the host nowhere.
for h in log-upload-os.hoyoverse.com sg-public-data-api.hoyoverse.com overseauspider.yuanshen.com \
         log-upload.mihoyo.com public-data-api.mihoyo.com uspider.yuanshen.com globaldp-prod-os01.starrails.com; do
  printf '127.0.0.1 %s\n::1 %s\n' "$h" "$h"
done > "$hosts"
check "blocked by lines of the player's own" nothoyo hosts check
sed -i '' 's/^127.0.0.1 log-upload.mihoyo.com/10.0.0.9 log-upload.mihoyo.com/' "$hosts"
fails_ok "a host sent somewhere real isn't blocked" nothoyo hosts check

finish
