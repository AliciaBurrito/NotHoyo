# Shared by the tests: a scratch folder that goes away afterwards, and a count of what failed.
# Each test sets suite before sourcing this and calls finish at the end.

root=$(cd "$(dirname "$0")/.." && pwd)
# With links resolved, since the scripts compare fully resolved paths.
work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
checks=0
fails=0
# As the scripts have it: a Steam account's 64-bit ID is this plus its userdata folder's number.
# shellcheck disable=SC2034 # used by the tests that source this
steam_id_base=76561197960265728
# In English whatever this Mac's language, as the tests look for English messages.
export NOTHOYO_LANGUAGES=en
# Stand-ins so no test can find, quit or open the real Steam, or touch the clipboard. A test can put its own earlier on PATH.
mkdir -p "$work/guard"
printf '#!/bin/sh\nexit 1\n' > "$work/guard/pgrep"
printf '#!/bin/sh\n' > "$work/guard/osascript"
printf '#!/bin/sh\n' > "$work/guard/open"
printf '#!/bin/sh\ncat > /dev/null\n' > "$work/guard/pbcopy"
chmod +x "$work/guard/pgrep" "$work/guard/osascript" "$work/guard/open" "$work/guard/pbcopy"
export PATH="$work/guard:$PATH"
# The real Trash is off limits too, so this fails unless a test gives its own stand-in.
export NOTHOYO_TRASH=/usr/bin/false
# XXMI downloads go to a folder that isn't there, so a game added to Steam never reaches GitHub.
export NOTHOYO_XXMI_API="file://$work/no-xxmi"

# check <what it checks> <command ...>: passes when the command succeeds.
check() {
  what=$1
  shift
  checks=$((checks + 1))
  if ! "$@"; then
    echo "FAIL: $what"
    fails=$((fails + 1))
  fi
}

# wait_for <command ...>: gives something running in the background up to ten seconds to pass.
wait_for() {
  i=0
  while [ "$i" -lt 50 ]; do
    "$@" && return 0
    sleep 0.2
    i=$((i + 1))
  done
  return 1
}

# same <what it checks> <expected> <got>
same() {
  checks=$((checks + 1))
  if [ "$2" != "$3" ]; then
    printf 'FAIL: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"
    fails=$((fails + 1))
  fi
}

# fails_ok <what it checks> <command ...>: passes when the command fails.
fails_ok() {
  what=$1
  shift
  checks=$((checks + 1))
  if "$@"; then
    echo "FAIL: $what"
    fails=$((fails + 1))
  fi
}

finish() {
  for f in "$work"/sanitizer.*; do
    [ -e "$f" ] || continue
    checks=$((checks + 1)) fails=$((fails + 1))
    echo "FAIL: a sanitizer report"
    grep -m 6 -E 'ERROR|runtime error|#[0-3] ' "$f"
  done
  if [ "$fails" -eq 0 ]; then
    # shellcheck disable=SC2154
    echo "==> $suite: all $checks checks passed"
  else
    echo "==> $suite: $fails of $checks checks failed"
    exit 1
  fi
}

# The Steam helper, built if it's missing or older than its source.
# With checked, the sanitizer build. Its reports land in $work, where finish counts them.
steam_helper() {
  command -v clang > /dev/null \
    || { echo "==> $suite: needs Xcode's command line tools: xcode-select --install" >&2; exit 1; }
  b=nothoyo-steam${1:+-$1}
  make -C "$root" -s "build/$b" >&2 || exit 1
  echo "$root/build/$b"
}
export ASAN_OPTIONS="log_path=$work/sanitizer" UBSAN_OPTIONS="log_path=$work/sanitizer:print_stacktrace=1"

# Skips the rest of the test when this Mac can't do a full build, saying what it's missing.
needs_full_build() {
  make -C "$root" -s check-tools > "$work/tools" 2>&1 && return 0
  echo "==> $suite: skipped, as building needs:"
  grep '^  ' "$work/tools"
  exit 0
}
