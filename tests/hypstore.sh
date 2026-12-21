#!/bin/sh
# Checks nothoyo-steam reading and writing HoYoPlay's DX12 tick, on LevelDB folders made by
# tests/leveldb.py.
set -u
suite=hypstore
. "$(dirname "$0")/lib.sh"
steam=$(steam_helper checked)
db() { python3 "$root/tests/leveldb.py" "$@"; }

on='{"nap_global":{"userSelectedDX12":true,"other":1},"hk4e_global":{"x":2}}'

for kind in utf16 latin1 table big; do
  case "$kind" in
    utf16) opts="" ;;
    latin1) opts=--latin1 ;;
    table) opts=--table ;;
    big) opts="--big --older {}" ;;
  esac
  d=$work/$kind
  db make "$d" "$on" $opts
  same "$kind: reads on" on "$("$steam" dx12-choice "$d")"
  check "$kind: set off" "$steam" set-dx12-choice "$d" off
  same "$kind: reads off" off "$("$steam" dx12-choice "$d")"
  same "$kind: the log has it, everything else kept" \
    '{"nap_global":{"userSelectedDX12":false,"other":1},"hk4e_global":{"x":2}}' "$(db read "$d")"
  check "$kind: the old log is backed up" test -f "$d.nothoyo-backup.log"
  size=$(wc -c < "$d/000003.log")
  check "$kind: setting it again" "$steam" set-dx12-choice "$d" off
  same "$kind: changes nothing" "$size" "$(wc -c < "$d/000003.log")"
done

# A table whose index gives a block a size too big to be real is skipped rather than read past.
d=$work/damaged
db make "$d" "$on" --damaged
"$steam" dx12-choice "$d" > /dev/null 2>&1
check "damaged table: doesn't crash" test $? -lt 128

# With only the default there, the tick gets added.
d=$work/default
db make "$d" '{"nap_global":{"useDX12ByDefault":true}}'
same "default only: reads on" on "$("$steam" dx12-choice "$d")"
"$steam" set-dx12-choice "$d" off
same "default only: the tick is added" '{"nap_global":{"useDX12ByDefault":true,"userSelectedDX12":false}}' "$(db read "$d")"
same "default only: reads off" off "$("$steam" dx12-choice "$d")"

# A log cut short, as when HoYoPlay is still open, can be read but is left alone.
d=$work/cut
db make "$d" "$on" --cut
same "cut log: still reads" on "$("$steam" dx12-choice "$d")"
cp "$d/000003.log" "$work/cut-before.log"
fails_ok "cut log: isn't written" sh -c '"$1" set-dx12-choice "$2" off 2> /dev/null' - "$steam" "$d"
check "cut log: stays as it was" cmp -s "$d/000003.log" "$work/cut-before.log"

d=$work/nonap
db make "$d" '{"hk4e_global":{"x":2}}'
fails_ok "no ZZZ entry: nothing to read" sh -c '"$1" dx12-choice "$2" > /dev/null' - "$steam" "$d"
fails_ok "no ZZZ entry: nothing written" sh -c '"$1" set-dx12-choice "$2" off 2> /dev/null' - "$steam" "$d"

finish
