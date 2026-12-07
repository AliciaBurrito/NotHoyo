#!/bin/sh
# Checks plugin/nothoyo.conf with both of NotProton's plugin parsers (the app's and the run
# script's), so a row NotProton would reject gets caught before a release.
#
#   tests/conf.sh <NotProton checkout>
set -eu

np=$1
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/plugins"
cp "$here/plugin/nothoyo.conf" "$work/plugins/"
fail=0

# The run script's parser, pulled straight out of the script.
fn=$(sed -n '/^np_conf_normalise() (/,/^)$/p' "$np/dylib/feats/compat_run.sh")
[ -n "$fn" ] || { echo "np_conf_normalise isn't in $np/dylib/feats/compat_run.sh"; exit 1; }
eval "$fn"
np_conf_normalise "$work/plugins" plugins plugin > "$work/run"
if grep '^!' "$work/run"; then
  echo "FAIL: the run script rejects the rows above"
  fail=1
fi

# The app's parser.
cc -O1 -o "$work/confdump" "$np/dylib/tests/confdump.c" "$np/dylib/feats/conf.c"
"$work/confdump" "$work" > "$work/app"
if grep '^!' "$work/app"; then
  echo "FAIL: the app rejects the rows above"
  fail=1
fi

rows=$(grep -c '^\[' "$here/plugin/nothoyo.conf")
for out in run app; do
  got=$(grep -v '^[!=]' "$work/$out" | cut -f1 | sort -u | grep -c .)
  if [ "$got" -ne "$rows" ]; then
    echo "FAIL: the $out parser found $got of $rows rows"
    fail=1
  fi
done

[ "$fail" -eq 0 ] && echo "==> conf: NotProton's app and run script both take all $rows rows"
exit "$fail"
