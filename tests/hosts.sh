#!/bin/sh
# Checks `nothoyo hosts unblock`, which takes out the /etc/hosts block older versions added, on a
# copy of a hosts file, run as you and without root.
set -u
suite=hosts
. "$(dirname "$0")/lib.sh"

hosts="$work/hosts"
export NOTHOYO_HOSTS_FILE="$hosts" NOTHOYO_HOSTS_AS=sh
nothoyo() { sh "$root/tools/nothoyo" "$@"; }

# The block as older versions wrote it.
old_block() {
  echo "# NotHoyo begin"
  for h in log-upload-os.hoyoverse.com sg-public-data-api.hoyoverse.com overseauspider.yuanshen.com \
           log-upload.mihoyo.com public-data-api.mihoyo.com uspider.yuanshen.com \
           globaldp-prod-os01.starrails.com globaldp-prod-cn01.bhsr.com; do
    printf '0.0.0.0 %s\n:: %s\n' "$h" "$h"
  done
  echo "# NotHoyo end"
}

printf '127.0.0.1\tlocalhost\n::1 localhost\n# mine\n10.0.0.1 nas\n' > "$hosts"
cp "$hosts" "$work/original"
old_block >> "$hosts"
check "unblock" nothoyo hosts unblock
same "the rest of the file is as it was" "$(cat "$work/original")" "$(cat "$hosts")"
check "unblocking with nothing blocked is fine" nothoyo hosts unblock
same "and changes nothing" "$(cat "$work/original")" "$(cat "$hosts")"

# With our end line edited away, only our own lines go, and nothing after them.
{ printf '127.0.0.1 localhost\n'; old_block | grep -v '^# NotHoyo end$'
  printf '0.0.0.0 mine.example\n10.0.0.2 nas\n'; } > "$hosts"
check "unblock without our end line" nothoyo hosts unblock
same "keeps the player's lines after it" "127.0.0.1 localhost
0.0.0.0 mine.example
10.0.0.2 nas" "$(cat "$hosts")"

# A hosts file that's a link stays one.
{ printf '127.0.0.1 localhost\n'; old_block; } > "$work/real-hosts"
rm -f "$hosts"
ln -s "$work/real-hosts" "$hosts"
nothoyo hosts unblock
check "a linked hosts file stays a link" test -L "$hosts"
same "and loses the block" "127.0.0.1 localhost" "$(cat "$work/real-hosts")"

fails_ok "nothing else is left of it" nothoyo hosts block

finish
