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

# The translations, with the reader that knows them. Each row they name has to be one of ours.
if grep -q -- '--lang' "$np/dylib/tests/confdump.c"; then
  cp -R "$here/plugin/translations" "$work/plugins/"
  "$work/confdump" --lang "$work/plugins" > "$work/lang"
  if grep '^!' "$work/lang"; then
    echo "FAIL: NotProton rejects the translations above"
    fail=1
  fi
  for id in $(grep -v '^[!=]' "$work/lang" | cut -f1 | sort -u); do
    grep -Fqx "[$id]" "$here/plugin/nothoyo.conf" || { echo "FAIL: a translation names $id, which isn't a row"; fail=1; }
  done
  # A launch line is matched by its file and arguments, so those have to be the conf's.
  grep '	launch	' "$work/lang" | cut -f3 | sed 's/^[^=]*= //' | while IFS= read -r rest; do
    grep -q "^launch *= [^=]*= $rest\$" "$here/plugin/nothoyo.conf" \
      || echo "FAIL: a translated launch line for $rest matches none of the conf's"
  done > "$work/launch"
  [ ! -s "$work/launch" ] || { cat "$work/launch"; fail=1; }
  langs=" and its translations"
else
  echo "==> conf: translations skipped, as $np's NotProton can't read them"
  langs=""
fi

rows=$(grep -c '^\[' "$here/plugin/nothoyo.conf")
for out in run app; do
  got=$(grep -v '^[!=]' "$work/$out" | cut -f1 | sort -u | grep -c .)
  if [ "$got" -ne "$rows" ]; then
    echo "FAIL: the $out parser found $got of $rows rows"
    fail=1
  fi
done

[ "$fail" -eq 0 ] && echo "==> conf: NotProton's app and run script both take all $rows rows$langs"
exit "$fail"
