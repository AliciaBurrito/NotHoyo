#!/bin/sh
# Checks the analytics block and the timeout fix in FEX's and Rosetta 2's Wine, loaded the way each
# loads them. The test build adds a .test name, as something else on this Mac may already block the real ones.
set -u
suite=block
. "$(dirname "$0")/lib.sh"

cc() { clang -O1 -Wall -Wextra -Werror -arch arm64 -arch x86_64 "$@"; }
cc -dynamiclib -fvisibility=hidden -lresolv -DBLOCK_TEST_HOST='"blocked.nothoyo.test"' \
  -o "$work/block.dylib" "$root"/src/block/*.c || exit 1
# And one that treats localhost like Star Rail's dispatch servers, with a shorter first request.
cc -dynamiclib -fvisibility=hidden -lresolv -DBLOCK_TEST_FIRST_HOST='"localhost"' -DFIRST_REQUEST_MS=300 \
  -o "$work/first.dylib" "$root"/src/block/*.c || exit 1
cc -dynamiclib -lresolv -o "$work/lookup.dylib" "$root/tests/block/lookup.c" || exit 1
cc -o "$work/client" "$root/tests/block/client.c" || exit 1
cc -o "$work/timeout" "$root/tests/block/timeout.c" || exit 1
unset NOTPROTON_NOTHOYO_ZENLESS_TIMEOUT NOTPROTON_NOTHOYO_GENSHIN_TIMEOUT

# FEX's Wine is arm64 and dlopens the block before or after Wine's network libraries. Rosetta 2's is
# x86_64 and inserts it at launch. arch drops DYLD_ variables unless -e passes them on.

# ask <fex|rosetta> <first|last|insert> <lookup> <name>
ask() {
  case "$2" in
    insert) arch -e "DYLD_INSERT_LIBRARIES=$work/block.dylib" -x86_64 "$work/client" - "$work/lookup.dylib" first "$3" "$4" ;;
    *) arch -arm64 "$work/client" "$work/block.dylib" "$work/lookup.dylib" "$2" "$3" "$4" ;;
  esac
}

# fix <fex|rosetta> <option=value> <few|many|late|later> <name>: the connections' timeouts after
# looking the name up.
fix() {
  case "$1" in
    rosetta) arch -e "DYLD_INSERT_LIBRARIES=$work/block.dylib" -e "NOTPROTON_NOTHOYO_$2" -x86_64 "$work/timeout" - "$3" "$4" ;;
    *) arch -e "NOTPROTON_NOTHOYO_$2" -arm64 "$work/timeout" "$work/block.dylib" "$3" "$4" ;;
  esac 2> /dev/null
}
# first <fex|rosetta> <env...>: a request to a dispatch server that looks it up twice, then a later one.
first() {
  wine=$1
  shift
  set -- -e "HOME=$work/home" "$@"
  case "$wine" in
    rosetta) arch -e "DYLD_INSERT_LIBRARIES=$work/first.dylib" "$@" -x86_64 "$work/client" - "$work/lookup.dylib" first first-request localhost ;;
    *) arch "$@" -arm64 "$work/client" "$work/first.dylib" "$work/lookup.dylib" first first-request localhost ;;
  esac
}
mkdir -p "$work/home/Library/Logs"
dispatch_log="$work/home/Library/Logs/NotHoyo/nothoyo-block.log"
# What each line of the log says, without its time and process.
said() { sed 's/^.* pid [0-9]* //' "$1" 2> /dev/null; }

untouched="1000 1000 | 1000 0 | 5000 1000 | 1000 1000 | 1000 1000"
fixed="60000 60000 | 60000 0 | 5000 1000 | 1000 1000 | 1000 1000"

# Runs a command, killing it after the given seconds.
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }

for wine in fex rosetta; do
  case $wine in
    fex) name=FEX loads="first last" load=first ;;
    *) name="Rosetta 2" loads=insert load=insert ;;
  esac
  echo "== $name"
  for how in $loads; do
    case $how in
      first) said="loaded before Wine's network libraries" ;;
      last) said="loaded after them" ;;
      *) said="inserted at launch" ;;
    esac
    same "$name, $said: both kinds of address, 0.0.0.0 and ::" \
      "blocked.nothoyo.test 0.0.0.0:443 :::443" "$(ask "$wine" "$how" getaddrinfo blocked.nothoyo.test)"
    same "$name, $said: gethostbyname too" \
      "blocked.nothoyo.test 0.0.0.0" "$(ask "$wine" "$how" gethostbyname blocked.nothoyo.test)"
    # Without the block this would ask a real DNS server, so it only runs once the block is in.
    if [ "$(ask "$wine" "$how" getaddrinfo4 blocked.nothoyo.test)" = "blocked.nothoyo.test 0.0.0.0:443" ]; then
      same "$name, $said: and DNS itself has no answer" "error 1" "$(ask "$wine" "$how" res_query blocked.nothoyo.test)"
    fi
  done
  same "$name: only IPv4 when that's all that's asked for" \
    "blocked.nothoyo.test 0.0.0.0:443" "$(ask "$wine" $load getaddrinfo4 blocked.nothoyo.test)"
  same "$name: only IPv6 likewise" "blocked.nothoyo.test :::443" "$(ask "$wine" $load getaddrinfo6 blocked.nothoyo.test)"
  same "$name: any case, with or without the last dot" \
    "Blocked.NotHoyo.TEST. 0.0.0.0:443" "$(ask "$wine" $load getaddrinfo4 Blocked.NotHoyo.TEST.)"
  same "$name: other names are looked up as usual" "localhost 127.0.0.1:443" "$(ask "$wine" $load getaddrinfo4 localhost)"
  # The answer is two lookups joined, which freeaddrinfo has to free like its own. Guard Malloc fails or
  # hangs under Rosetta 2 in some VMs, GitHub's included, so it's tried first with a 30 second limit.
  case $wine in
    fex) gm="arch -e DYLD_INSERT_LIBRARIES=/usr/lib/libgmalloc.dylib -arm64 $work/client $work/block.dylib" ;;
    *) gm="arch -e DYLD_INSERT_LIBRARIES=/usr/lib/libgmalloc.dylib:$work/block.dylib -x86_64 $work/client -" ;;
  esac
  if [ "$wine" = rosetta ] && [ -z "$(limit 30 arch -e DYLD_INSERT_LIBRARIES=/usr/lib/libgmalloc.dylib -x86_64 \
       "$work/client" - "$work/lookup.dylib" first getaddrinfo localhost 2> /dev/null)" ]; then
    echo "== $name: skipping the Guard Malloc check, as it doesn't run under Rosetta 2 here"
  else
    want="blocked.nothoyo.test 0.0.0.0:443 :::443"
    freed=$(limit 30 $gm "$work/lookup.dylib" first getaddrinfo blocked.nothoyo.test 2> "$work/freed.err")
    same "$name: the answer frees cleanly" "$want" "$freed"
    [ "$freed" = "$want" ] || tail -n 5 "$work/freed.err"
  fi

  # The timeout fix changes only the game's connections still on one second, and nothing else.
  same "$name: the timeout fix gives the game's connections a minute" "$fixed" \
    "$(fix "$wine" ZENLESS_TIMEOUT=1 few blocked.nothoyo.test)"
  same "$name: and leaves them alone with its option off" "$untouched" \
    "$(fix "$wine" ZENLESS_TIMEOUT=0 few blocked.nothoyo.test)"
  same "$name: or for any other name" "$untouched" "$(fix "$wine" ZENLESS_TIMEOUT=1 few localhost)"
  same "$name: or with only the other game's option on" "$untouched" \
    "$(fix "$wine" GENSHIN_TIMEOUT=1 few blocked.nothoyo.test)"
  same "$name: or when there are more than a game's few" "$untouched | 1000 1000 | 1000 1000 | 1000 1000" \
    "$(fix "$wine" ZENLESS_TIMEOUT=1 many blocked.nothoyo.test)"
  same "$name: even when the connections only appear after a few lookups" "$fixed" \
    "$(fix "$wine" ZENLESS_TIMEOUT=1 late blocked.nothoyo.test)"
  same "$name: but it stops looking after six" "$untouched" "$(fix "$wine" ZENLESS_TIMEOUT=1 later blocked.nothoyo.test)"

  # Star Rail's dispatch servers are blocked for its first request only.
  rm -f "$dispatch_log"
  same "$name: a dispatch server is blocked for the first request, then looked up as usual" \
    "localhost 0.0.0.0:443
localhost 0.0.0.0:443
localhost 127.0.0.1:443" "$(first "$wine" -e NOTPROTON_NOTHOYO_STARRAIL=1)"
  same "$name: and Star Rail's launches log what each lookup got" \
    "getaddrinfo localhost: blocked, first request
getaddrinfo localhost: blocked, first request
getaddrinfo localhost: allowed, after the first request" "$(said "$dispatch_log")"
  rm -f "$dispatch_log"
  first "$wine" > /dev/null
  check "$name: other games' launches don't" test ! -e "$dispatch_log"
  # A log past its limit starts again.
  head -c 300000 /dev/zero | tr '\0' x > "$dispatch_log"
  first "$wine" -e NOTPROTON_NOTHOYO_STARRAIL=1 > /dev/null
  same "$name: and the log is kept short" 3 "$(wc -l < "$dispatch_log" | tr -d ' ')"
done

finish
