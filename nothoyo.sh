#!/bin/sh
# Installs NotHoyo into NotProton, then offers to set up HoYoPlay in Steam. Run it again to update,
# or to put NotHoyo back after NotProton reinstalls itself.

set -eu

release_zip="https://github.com/AliciaBurrito/NotHoyo/releases/latest/download/NotHoyo.zip"
# The patch, pinned to one release and checked before it's used. About shows the version.
patch_version=1.1
patch_zip=https://github.com/AliciaBurrito/patch/releases/download/1.1/patch.zip
patch_sha256=3e034960275104913a347f91bf539d1f94b3aeb9f636e2fe724b50335580c7cb
# The tests use a local patch with its own hash. Other addresses are ignored, as updates run this
# with the game's environment.
case "${NOTHOYO_PATCH_ZIP-}" in
  file://*) patch_zip=$NOTHOYO_PATCH_ZIP patch_sha256=${NOTHOYO_PATCH_SHA256:-$patch_sha256} ;;
esac

support="$HOME/Library/Application Support"
plugins="$support/notproton/plugins"
steam="$support/Steam"
logs_dir="$HOME/Library/Logs/NotHoyo"
# What the installer said and was told, for Save Logs.
install_log="$logs_dir/nothoyo-install.log"
# A Steam account's 64-bit ID is this plus the number its userdata folder goes by.
steam_id_base=76561197960265728
name="HoYoPlay"

plugin_only=0
yes=0
reinstall=0
repair=0
logs=0
prefixes=0
mods=0
region=""
uninstall=0
# Prints $1 in the Mac's language through nothoyo, once it's installed, with {1}, {2} and so on
# filled in. It's a subshell so its variables don't clobber ours.
files=""
words() (
  for nothoyo in "$files/plugins/nothoyo/nothoyo" "$plugins/nothoyo/nothoyo"; do
    [ -f "$nothoyo" ] && sh "$nothoyo" text "$@" 2> /dev/null && return
  done
  msg=$1
  shift
  out=""
  while :; do
    case "$msg" in
      *"{"[1-9]"}"*) ;;
      *) break ;;
    esac
    before=${msg%%"{"[1-9]"}"*}
    msg=${msg#"$before"}
    n=${msg%%"}"*}
    n=${n#"{"}
    msg=${msg#*"}"}
    if [ "$n" -le $# ]; then eval "value=\${$n}"; else value="{$n}"; fi
    out=$out$before$value
  done
  printf '%s\n' "$out$msg"
)

# Prints $1 the way words does. say "" puts a blank line before the next step, never two in a
# row and never at the very top.
gapped=1
say() {
  if [ $# = 1 ] && [ -z "$1" ]; then
    [ "$gapped" = 1 ] || { echo; gapped=1; }
    return 0
  fi
  said=$(words "$@")
  printf '%s\n' "$said"
  printf '%s\n' "$said" 2> /dev/null >> "$install_log" || true
  gapped=0
}
die() {
  say ""
  said=$(words "$@")
  printf '%s\n' "$said" >&2
  printf '%s\n' "$said" 2> /dev/null >> "$install_log" || true
  gapped=0
  exit 1
}
# Stops because the player chose to, which isn't an error.
stop() { say "$@"; exit 1; }

# Drops keys pressed before a question appears, so a stray Return can't answer it.
drop_early_keys() {
  /usr/bin/perl -MPOSIX -e 'tcflush(0, TCIFLUSH)' < /dev/tty 2> /dev/null || true
}

# Ask on the terminal, since the script itself may be coming in on stdin. No terminal means no.
# The question goes on a line of its own, with a blank line above it and after the answer.
ask() {
  [ "$yes" = 1 ] && return 0
  { : > /dev/tty; } 2> /dev/null || return 1
  say ""
  drop_early_keys
  printf '%s [Y/n] ' "$(words "$@")" > /dev/tty
  read -r answer < /dev/tty || answer=""
  printf '%s [Y/n] %s\n' "$(words "$@")" "$answer" 2> /dev/null >> "$install_log" || true
  echo > /dev/tty
  gapped=1
  case "$answer" in [nN]*) return 1 ;; esac
}

# The same, for something that shouldn't happen without asking. Only a typed yes counts, not --yes.
ask_no() {
  [ "$yes" = 1 ] && return 1
  { : > /dev/tty; } 2> /dev/null || return 1
  say ""
  drop_early_keys
  printf '%s [y/N] ' "$(words "$@")" > /dev/tty
  read -r answer < /dev/tty || answer=""
  printf '%s [y/N] %s\n' "$(words "$@")" "$answer" 2> /dev/null >> "$install_log" || true
  echo > /dev/tty
  gapped=1
  case "$answer" in [yY]*) return 0 ;; *) return 1 ;; esac
}

usage() {
  say "  nothoyo.sh                 install the plugin, then ask about the rest
  nothoyo.sh --plugin-only   install the plugin and stop there
  nothoyo.sh --yes           say yes to every question
  nothoyo.sh --reinstall     install HoYoPlay again, into the prefix its
                             shortcut already has
  nothoyo.sh --global        use the global HoYoPlay, whatever this Mac's region
  nothoyo.sh --cn            use China's HoYoPlay, whatever this Mac's region
  nothoyo.sh --repair        put NotHoyo's Steam shortcuts back to their default
                             options, and add back games you removed from Steam
  nothoyo.sh --logs          put NotHoyo's logs in a zip on your Desktop, for a
                             bug report
  nothoyo.sh --prefixes      list NotHoyo's prefixes and their sizes, and choose
                             ones to remove
  nothoyo.sh --uninstall     remove NotHoyo, keeping your games, prefixes and
                             shortcuts unless you choose to remove them
  nothoyo.sh --help          show this"
}

# Whether anything but a region was asked for, which skips the menu.
options=0
# Whether the player picked a HoYoPlay to install from the menu, so it isn't asked about again.
# When an older installer hands over to this one, the player has already answered its menu.
handed=${NOTHOYO_HANDED_OVER-}
unset NOTHOYO_HANDED_OVER
picked=0
[ "$handed" != picked ] || picked=1
for arg in "$@"; do
  case "$arg" in
    --plugin-only) plugin_only=1; options=1 ;;
    --yes) yes=1; options=1 ;;
    --reinstall) reinstall=1; options=1 ;;
    --global) region=global ;;
    --cn) region=cn ;;
    --repair) repair=1; options=1 ;;
    --logs) logs=1; options=1 ;;
    --prefixes) prefixes=1; options=1 ;;
    --uninstall) uninstall=1; options=1 ;;
    -h | --help) usage; exit 0 ;;
    *) say "nothoyo.sh doesn't know {1}. Run it with --help to see what it can do." "$arg" >&2; exit 2 ;;
  esac
done

# Steam rewrites its shortcuts and settings when it quits, so it has to be closed to change them.
# $1 says why, with {1} and so on filled in from the other arguments. FALSE if the player keeps it open.
was_running=0
close_steam() {
  pgrep -x steam_osx > /dev/null || return 0
  say ""
  say "$@"
  ask "Close it now?" || return 1
  was_running=1
  i=0
  while pgrep -x steam_osx > /dev/null; do
    # Steam turns a quit down while HoYoPlay is still running, so it's asked again until it goes.
    [ $((i % 5)) != 0 ] || osascript -e 'quit app "Steam"' > /dev/null 2>&1 || true
    i=$((i + 1))
    [ "$i" -le 60 ] || die "Steam didn't close. Quit HoYoPlay and Steam yourself, then run this installer again."
    sleep 1
  done
}

if [ -t 1 ] && [ -z "$handed" ]; then
  cat <<'BANNER'
    _   __      __  __  __
   / | / /___  / /_/ / / /___  __  ______
  /  |/ / __ \/ __/ /_/ / __ \/ / / / __ \
 / /|  / /_/ / /_/ __  / /_/ / /_/ / /_/ /
/_/ |_/\____/\__/_/ /_/\____/\__, /\____/
                             /____/

BANNER
fi
gapped=1

tmp=$(mktemp -d)
trap 'status=$?; rm -rf "$tmp"; echo "=== exit $status" 2> /dev/null >> "$install_log" || true' EXIT
# Each run starts with its time and options. Only the last few hundred lines are kept.
mkdir -p "$logs_dir" 2> /dev/null || true
if [ "$(wc -l 2> /dev/null < "$install_log" || echo 0)" -gt 500 ]; then
  tail -n 300 "$install_log" > "$install_log.tmp" 2> /dev/null && mv -f "$install_log.tmp" "$install_log" || true
fi
echo "=== $(date '+%F %T') nothoyo.sh $* ===" 2> /dev/null >> "$install_log" || true

[ "$(uname)" = Darwin ] || die "NotHoyo is for macOS only."

# Whether the prefix with Steam id $1 holds China's HoYoPlay, by its registry.
is_cn() {
  grep -q '^\[Software\\\\miHoYo\\\\HYP\\\\1_' "$steam/steamapps/compatdata/$1/pfx/user.reg" 2> /dev/null
}

# Which HoYoPlays NotHoyo set up in Steam, cn and global, one per line.
hoyoplays() {
  hp="$plugins/nothoyo/nothoyo-steam"
  [ -x "$hp" ] || return 0
  for vdf in "$steam"/userdata/*/config/shortcuts.vdf; do
    [ -f "$vdf" ] || continue
    "$hp" shortcuts "$vdf" 2> /dev/null | awk -F '\t' \
      '$2 ~ /\/launcher\.exe$/ && (" " $3 " ") ~ / NOTPROTON_NOTHOYO_HOYOPLAY=1 / { print $1 }'
  done | while read -r id; do
    if is_cn "$id"; then echo cn; else echo global; fi
  done | sort -u
}

# Succeeds once a game has XXMI's files. A download that failed can leave an empty XXMI folder.
have_mods() {
  for d in "$support/NotHoyo/XXMI"/*/Mods; do
    [ -d "$d" ] && return 0
  done
  return 1
}

# Whether NotHoyo's files are still around. NotProton removes the plugin when it reinstalls itself, but not these.
# The install log doesn't count, since every run of this script writes to it.
have_leftovers() {
  for f in "$support/NotHoyo" "$HOME/Library/Caches/NotHoyo" "$logs_dir"/nothoyo-sync.log \
    "$logs_dir"/nothoyo-block.log "$logs_dir"/nothoyo-xxmi.log; do
    [ -e "$f" ] && return 0
  done
  return 1
}

# NotHoyo's games that XXMI Mods works with, one exe per line.
xxmi_games() {
  hp="$plugins/nothoyo/nothoyo-steam"
  [ -x "$hp" ] || return 0
  for vdf in "$steam"/userdata/*/config/shortcuts.vdf; do
    [ -f "$vdf" ] || continue
    "$hp" shortcuts "$vdf" 2> /dev/null | awk -F '\t' \
      '$2 ~ /\/(StarRail|GenshinImpact|YuanShen|ZenlessZoneZero|BH3)\.exe$/ && (" " $3 " ") ~ / NOTPROTON_NOTHOYO_[A-Z0-9]+=1 / { print $2 }'
  done | sort -u
}

# Shows a menu of what --help lists. The first time, that's only once NotHoyo and a HoYoPlay are
# set up, and otherwise it fails. It also fails with nobody to ask. Tests answer it with
# NOTHOYO_MENU_ANSWER, one number per menu.
answers=${NOTHOYO_MENU_ANSWER-}
back=0
menu() {
  [ "$back" = 1 ] || [ -f "$plugins/nothoyo/nothoyo" ] || return 1
  if [ -n "${NOTHOYO_MENU_ANSWER-}" ]; then
    [ -n "$answers" ] || return 1
  else
    { : < /dev/tty; } 2> /dev/null || return 1
  fi
  have=$(hoyoplays)
  # A region without its HoYoPlay yet goes on to set it up instead, but only the first time.
  if [ -n "$region" ] && ! printf '%s\n' "$have" | grep -qx "$region"; then
    [ "$back" = 1 ] || return 1
    region=""
  fi
  [ -n "$have" ] || [ "$back" = 1 ] || return 1
  # Each HoYoPlay there is can be reinstalled, and the other region's is offered when there's
  # only one. Updating and repairing cover them all.
  actions="update"
  case "$have" in *global*) actions="$actions reinstall_global" ;; esac
  case "$have" in *cn*) actions="$actions reinstall_cn" ;; esac
  case "$have" in *global*) ;; *) actions="$actions global" ;; esac
  case "$have" in *cn*) ;; *) actions="$actions cn" ;; esac
  ! have_mods || actions="$actions mods"
  [ -z "$have" ] || actions="$actions repair"
  actions="$actions prefixes logs uninstall quit"
  default=1
  # Once it's uninstalled, Return quits rather than putting it back.
  if [ ! -f "$plugins/nothoyo/nothoyo" ]; then
    actions="install quit"
    default=2
  fi
  say ""
  case "$back $have" in
    "1 "*) say "What would you like to do?" ;;
    *cn*global* | *global*cn*)
      say "NotHoyo, HoYoPlay and 米哈游启动器 are already set up.
What would you like to do?" ;;
    "0 cn") say "NotHoyo and {1} are already set up.
What would you like to do?" "米哈游启动器" ;;
    *) say "NotHoyo and {1} are already set up.
What would you like to do?" "HoYoPlay" ;;
  esac
  say ""
  n=0
  for a in $actions; do
    n=$((n + 1))
    case "$a" in
      install) label=$(say "Install NotHoyo") ;;
      update) label=$(say "Update NotHoyo (default)") ;;
      reinstall_global) label=$(say "Reinstall {1}" "HoYoPlay") ;;
      reinstall_cn) label=$(say "Reinstall {1}" "米哈游启动器") ;;
      cn) label=$(say "Install HoYoPlay for mainland China (米哈游启动器)") ;;
      global) label=$(say "Install the global HoYoPlay") ;;
      mods) label=$(say "Open the XXMI Mods folder") ;;
      repair) label=$(say "Repair NotHoyo's Steam shortcuts") ;;
      prefixes) label=$(say "Manage NotHoyo's prefixes") ;;
      logs) label=$(say "Copy NotHoyo's logs to your Desktop") ;;
      uninstall) label=$(say "Uninstall NotHoyo") ;;
      quit) label=$(say "Quit") ;;
    esac
    printf '  %s  %s\n' "$n" "$label"
  done
  gapped=0
  say ""
  while :; do
    if [ -n "$answers" ]; then
      choice=${answers%% *}
      answers=${answers#"$choice"}
      answers=${answers# }
    else
      drop_early_keys
      printf '%s ' "$(words "Choose 1-{1} [{2}]:" "$n" "$default")" > /dev/tty
      read -r choice < /dev/tty || choice=$n
      echo > /dev/tty
    fi
    [ -n "$choice" ] || choice=$default
    case "$choice" in
      *[!0-9]*) ;;
      *) [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ] && break ;;
    esac
    [ -z "${NOTHOYO_MENU_ANSWER-}" ] || exit 2
  done
  # With only China's HoYoPlay, the rest is about that one.
  [ -n "$region" ] || [ "$have" != cn ] || region=cn
  case "$(echo $actions | cut -d' ' -f"$choice")" in
    reinstall_global) reinstall=1; region=global ;;
    reinstall_cn) reinstall=1; region=cn ;;
    cn) region=cn; picked=1 ;;
    global) region=global; picked=1 ;;
    mods) mods=1 ;;
    repair) repair=1 ;;
    prefixes) prefixes=1 ;;
    logs) logs=1 ;;
    uninstall) uninstall=1 ;;
    quit) exit 0 ;;
  esac
  say ""
}

# Whether there's a player to show the prefix menu to. --yes never removes a prefix.
can_ask() { [ "$yes" = 0 ] && [ -t 1 ] && { : < /dev/tty; } 2> /dev/null; }

# Moves prefixes to the Trash, after closing Steam. $1 is yes to remove their shortcuts too.
trash_prefixes() {
  own=""
  [ "$1" != yes ] || own=--shortcuts
  shift
  if ! close_steam "Steam needs to close to remove prefixes. It will reopen afterwards."; then
    say "Nothing was removed."
    return 0
  fi
  sh "$plugins/nothoyo/nothoyo" prefixes trash $own "$@" || true
  gapped=0
  stale=1
  for id in "$@"; do
    [ ! -e "$steam/steamapps/compatdata/$id" ] || continue
    [ "$trashed" = 1 ] || say "What you removed takes up space until you empty the Trash."
    trashed=1
  done
}

# Why a prefix in state $1 can't be removed.
why_kept() {
  case "$1" in
    running) say "It can't be removed while it's running." ;;
    shared) say "It can't be removed, as a shortcut that doesn't use NotHoyo needs it." ;;
    unreadable) say "It can't be removed, as Steam's shortcuts can't be read." ;;
    *) say "It can't be removed here, as NotHoyo isn't sure it's safe." ;;
  esac
}

# One of the rows `nothoyo prefixes rows` prints.
remove_prefix() {
  IFS='	' read -r id _ label size kind in_steam state inside <<ROW
$1
ROW
  if [ "$state" != ok ]; then
    why_kept "$state"
    return 0
  fi
  if [ "$kind" = hoyoplay ]; then
    if [ "$inside" != - ]; then
      say "Removing {1}'s prefix uninstalls {1} and the games inside it: {2}.
You'd have to download them again. Their Steam shortcuts go too." "$label" "$inside"
    else
      say "Removing {1}'s prefix uninstalls {1}. Its Steam shortcut goes too." "$label"
    fi
    ask_no "Move {1}'s prefix ({2}) to the Trash?" "$label" "$size" || return 0
    trash_prefixes yes "$id"
    return 0
  fi
  say "This only removes the settings and login in {1}'s prefix.
The game itself stays installed." "$label"
  ask_no "Move {1}'s prefix ({2}) to the Trash?" "$label" "$size" || return 0
  shortcut_too=no
  if [ "$in_steam" = yes ]; then
    say "If you keep its Steam shortcut, the game starts with a new prefix next time."
    ! ask_no "Remove {1}'s Steam shortcut too?" "$label" || shortcut_too=yes
  fi
  trash_prefixes "$shortcut_too" "$id"
}

# Every prefix that can be removed, on every page.
remove_all_prefixes() {
  all=$(awk -F '\t' '$7 == "ok" { print $1 }' "$tmp/rows")
  size=$(cd "$steam/steamapps/compatdata" && du -shc $all 2> /dev/null | tail -n 1 | cut -f1 | tr -d ' ')
  say "This removes {1} prefixes ({2}), with the settings and logins in them." "$can_remove" "$size"
  [ "$can_remove" = "$total" ] || say "The ones that can't be removed are kept."
  shortcut_too=no
  if awk -F '\t' '$7 == "ok" && $5 == "hoyoplay" { found = 1 } END { exit !found }' "$tmp/rows"; then
    say "It also uninstalls HoYoPlay and the games inside it, and removes the Steam
shortcuts of everything on the list. You'd have to download the games again."
    shortcut_too=yes
  fi
  ask_no "Move all {1} prefixes to the Trash?" "$can_remove" || return 0
  if [ "$shortcut_too" = no ] && awk -F '\t' '$7 == "ok" && $6 == "yes" { found = 1 } END { exit !found }' "$tmp/rows"; then
    ! ask_no "Remove their Steam shortcuts too?" || shortcut_too=yes
  fi
  trash_prefixes "$shortcut_too" $all
}

# Lists the prefixes, seven to a page so that 8, 9 and 0 always mean the same, and removes the ones
# the player picks. Sets emptied to 1 if that was all of them.
manage_prefixes() {
  first=1 stale=1 emptied=0
  while :; do
    if [ "$stale" = 1 ]; then
      say ""
      say "Checking NotHoyo's prefixes..."
      sh "$plugins/nothoyo/nothoyo" prefixes rows > "$tmp/rows" || die "NotHoyo's prefixes couldn't be read."
      stale=0
    fi
    total=$(awk 'END { print NR }' "$tmp/rows")
    can_remove=$(awk -F '\t' '$7 == "ok" { n++ } END { print n + 0 }' "$tmp/rows")
    if [ "$total" = 0 ]; then
      emptied=$trashed
      [ "$emptied" = 1 ] || say "NotHoyo has no prefixes."
      return 0
    fi
    pages=$(((total + 6) / 7))
    [ "$first" -le "$total" ] || first=$(((pages - 1) * 7 + 1))
    sed -n "${first},$((first + 6))p" "$tmp/rows" > "$tmp/page"
    say ""
    say "NotHoyo's prefixes:"
    say ""
    n=0
    while IFS='	' read -r _ line _ _ kind _ state inside; do
      n=$((n + 1))
      printf '  %s  %s\n' "$n" "$line"
      [ "$inside" = - ] || printf '     %s\n' "$(say "Holds these games: {1}" "$inside")"
      [ "$state" = ok ] || printf '     %s\n' "$(why_kept "$state")"
    done < "$tmp/page"
    echo
    [ "$can_remove" -lt 2 ] || printf '  8  %s\n' "$(say "Remove all")"
    [ "$pages" = 1 ] || printf '  9  %s\n' "$(say "Next page (this is {1} of {2})" "$(((first + 6) / 7))" "$pages")"
    if [ "$uninstall" = 1 ]; then
      printf '  0  %s\n' "$(say "Continue uninstalling NotHoyo")"
    else
      printf '  0  %s\n' "$(say "Back")"
    fi
    gapped=0
    say ""
    say "Removing a game's prefix doesn't uninstall the game. Games are installed in
HoYoPlay's prefix, unless you picked another folder for them."
    say ""
    drop_early_keys
    printf '%s ' "$(say "Choose a prefix to remove [0]:")" > /dev/tty
    read -r choice < /dev/tty || choice=0
    echo > /dev/tty
    gapped=1
    case "$choice" in
      '' | 0) return 0 ;;
      [1-7]) [ "$choice" -gt "$n" ] || remove_prefix "$(sed -n "${choice}p" "$tmp/page")" ;;
      8) [ "$can_remove" -lt 2 ] || remove_all_prefixes ;;
      9) if [ "$((first + 7))" -le "$total" ]; then first=$((first + 7)); else first=1; fi ;;
    esac
  done
}

# Downloads release $1 and runs its installer with the choices the player made here. It fails if the
# release can't be downloaded or isn't signed with NotHoyo's key.
hand_over() {
  say "Downloading NotHoyo..."
  mkdir -p "$tmp/latest"
  sh "$files/plugins/nothoyo/nothoyo" update fetch "$1" "$tmp/latest" 2>> "$install_log" || return 1
  : > "$tmp/handed-over"
  set --
  [ "$reinstall" = 0 ] || set -- "$@" --reinstall
  [ "$repair" = 0 ] || set -- "$@" --repair
  [ -z "$region" ] || set -- "$@" "--$region"
  how=menu
  [ "$picked" = 0 ] || how=picked
  status=0
  NOTHOYO_HANDED_OVER=$how NOTHOYO_ZIP="file://$tmp/latest/NotHoyo.zip" sh "$tmp/latest/nothoyo.sh" "$@" || status=$?
  exit "$status"
}

# Does what the options or the menu asked for. It runs in a subshell, so wherever it stops, the
# menu can come back. It isn't indented, as the messages in it run over several lines.
job() {
if [ "$mods" = 1 ]; then
  sh "$plugins/nothoyo/nothoyo" xxmi open || exit
  exit 0
fi

if [ "$logs" = 1 ]; then
  [ -f "$plugins/nothoyo/nothoyo" ] || die "NotHoyo isn't installed."
  sh "$plugins/nothoyo/nothoyo" logs || exit
  gapped=0
  say ""
  exit 0
fi

trashed=0
managed=0
if [ "$prefixes" = 1 ]; then
  [ -f "$plugins/nothoyo/nothoyo" ] || die "NotHoyo isn't installed."
  if can_ask; then
    manage_prefixes
    managed=1
    if [ "$emptied" = 1 ] && ask_no "NotHoyo has no prefixes left. Uninstall NotHoyo too?"; then
      uninstall=1
    else
      [ "$was_running" = 0 ] || open -n -a Steam
      exit 0
    fi
  else
    sh "$plugins/nothoyo/nothoyo" prefixes || exit
    gapped=0
    say ""
    exit 0
  fi
fi

if [ "$uninstall" = 1 ]; then
  if [ ! -d "$plugins/nothoyo" ] && [ ! -f "$plugins/nothoyo.conf" ]; then
    have_leftovers || die "NotHoyo isn't installed."
    say "NotHoyo's plugin is already gone, so this only removes what it left behind.
Your Steam shortcuts are kept."
  fi
  if [ "$managed" = 0 ] && can_ask && [ -f "$plugins/nothoyo/nothoyo" ] && sh "$plugins/nothoyo/nothoyo" prefixes any; then
    say "Uninstalling NotHoyo keeps your games and their prefixes."
    ! ask_no "Choose prefixes to remove too?" || manage_prefixes
  fi
  # Shortcuts with a NotHoyo row on, for every Steam account, read before the Steam helper is removed.
  helper="$plugins/nothoyo/nothoyo-steam"
  : > "$tmp/ours"
  if [ -x "$helper" ]; then
    for vdf in "$steam"/userdata/*/config/shortcuts.vdf; do
      [ -f "$vdf" ] || continue
      "$helper" shortcuts "$vdf" 2> /dev/null | awk -F '\t' -v vdf="$vdf" \
        '(" " $3 " ") ~ / NOTPROTON_NOTHOYO_[A-Z0-9_]+=1 / { print vdf "\t" $1 "\t" $3 }'
    done > "$tmp/ours"
  fi
  kept=0
  if [ -s "$tmp/ours" ]; then
    say "{1} of your Steam shortcuts use NotHoyo. Removing them from Steam keeps their
games and prefixes." "$(grep -c . "$tmp/ours")"
    if ! ask_no "Remove them from Steam too?"; then
      kept=1
    elif ! close_steam "Steam needs to close to remove them. It will reopen afterwards.
If you keep it open, you'll need to run this installer again later to finish."; then
      stop "NotHoyo is still installed. When you're ready, quit Steam and run this installer
again to finish uninstalling."
    else
      backed=""
      while IFS='	' read -r vdf id _; do
        # A copy of each file as it was, under its own name so an earlier copy isn't replaced.
        [ "$backed" = "$vdf" ] || { cp "$vdf" "$vdf.before-nothoyo-uninstall"; backed=$vdf; }
        grid="$(dirname "$vdf")/grid"
        if "$helper" remove-shortcut "$vdf" "$id"; then
          rm -f "$grid/${id}p.png" "$grid/${id}_hero.png" "$grid/${id}_logo.png" "$grid/${id}.png"
        else
          say "A shortcut couldn't be removed from Steam, so it's kept."
        fi
      done < "$tmp/ours"
    fi
  fi
  # Mods are the player's own, so they stay unless the player says otherwise.
  keep_mods=0
  if have_mods; then
    ask_no "Remove NotHoyo's XXMI folder and the mods in it too?" || keep_mods=1
  fi
  # Logs are kept by default, since the player may be uninstalling because of a bug.
  drop_logs=0
  ! ask_no "Remove NotHoyo's logs too? They're useful if you're reporting a bug." || drop_logs=1
  # The prefixes are kept, so list them now, while NotHoyo can still tell which are its own.
  [ ! -f "$plugins/nothoyo/nothoyo" ] || sh "$plugins/nothoyo/nothoyo" prefixes > "$tmp/prefixes" 2> /dev/null || true
  # A copy of the translations, so the rest of the uninstall is still translated.
  if [ -f "$plugins/nothoyo/nothoyo" ]; then
    rm -rf "$tmp/words"
    mkdir -p "$tmp/words/plugins/nothoyo" "$tmp/words/plugins/translations"
    cp "$plugins/nothoyo/nothoyo" "$tmp/words/plugins/nothoyo/"
    [ ! -d "$plugins/translations/nothoyo" ] || cp -R "$plugins/translations/nothoyo" "$tmp/words/plugins/translations/"
    files="$tmp/words"
  fi
  # The conf goes first, so NotProton never sees it without its files.
  rm -f "$plugins/nothoyo.conf"
  rm -rf "$plugins/nothoyo" "$plugins/translations/nothoyo" "$HOME/Library/Caches/NotHoyo"
  if [ "$keep_mods" = 1 ]; then
    find "$support/NotHoyo" -mindepth 1 -maxdepth 1 ! -name XXMI -exec rm -rf {} +
  else
    rm -rf "$support/NotHoyo"
  fi
  [ "$drop_logs" = 0 ] || rm -rf "$logs_dir"
  rmdir "$plugins/translations" 2> /dev/null || true
  say ""
  if [ "$kept$trashed" = 11 ]; then
    say "NotHoyo is uninstalled. The Steam shortcuts you kept will start without it now."
  elif [ "$kept" = 1 ]; then
    say "NotHoyo is uninstalled. Your games, their prefixes and their Steam shortcuts
are kept, but they'll start without NotHoyo now."
  elif [ "$trashed" = 1 ]; then
    say "NotHoyo is uninstalled."
  else
    say "NotHoyo is uninstalled. Your games and their prefixes are kept."
  fi
  if [ "$kept" = 1 ]; then
    awk -F '\t' '(" " $3 " ") ~ / NOTPROTON_NOTHOYO_STARRAIL=1 / { found = 1 } END { exit !found }' "$tmp/ours" \
      && say "Star Rail won't start properly without NotHoyo, so remove its shortcut or
install NotHoyo again."
  fi
  [ "$keep_mods" = 0 ] || say "Your mods are still in {1}." "$support/NotHoyo/XXMI"
  ids=$(awk '/^  [0-9]+  / { print $1 }' "$tmp/prefixes" 2> /dev/null | while read -r id; do
    [ ! -d "$steam/steamapps/compatdata/$id" ] || echo "$id"
  done)
  if [ -n "$ids" ]; then
    size=$(cd "$steam/steamapps/compatdata" && du -shc $ids 2> /dev/null | tail -n 1 | cut -f1 | tr -d ' ')
    say ""
    if [ -n "$size" ] && [ "$trashed" = 1 ]; then
      say "The prefixes you kept take up {1}. To free it, delete them from the Prefixes
page in NotProton." "$size"
    elif [ -n "$size" ]; then
      say "Your games and their prefixes take up {1}. To free it, delete them from
the Prefixes page in NotProton. HoYoPlay's prefix holds the games it installed." "$size"
    else
      say "To free the space your games and their prefixes take up, delete them from
the Prefixes page in NotProton. HoYoPlay's prefix holds the games it installed."
    fi
  fi
  [ "$was_running" = 0 ] || open -n -a Steam
  exit 0
fi
# The logs folder may have just been removed by an uninstall from the menu.
mkdir -p "$logs_dir" 2> /dev/null || true
[ -d "$support/notproton" ] || die "NotProton isn't installed yet.
Install it first, then run this installer again."

# Older NotProton versions don't know some of our plugin fields and reject the whole file.
np_version=$(cat "$support/notproton/dylib.version" 2> /dev/null || true)
np_major=$(echo "$np_version" | cut -d. -f1)
np_minor=$(echo "$np_version" | cut -d. -f2)
np_patch=$(echo "$np_version" | cut -d. -f3)
# A version like 1.3 has no third number, and anything after the digits is dropped.
np_patch=${np_patch%%[!0-9]*}
np_patch=${np_patch:-0}
case "$np_major$np_minor" in
  ''|*[!0-9]*) die "Couldn't tell which NotProton version is installed.
Open NotProton once, then run this installer again." ;;
esac
[ "$np_major" -gt 1 ] || { [ "$np_major" -eq 1 ] && { [ "$np_minor" -gt 3 ] \
  || { [ "$np_minor" -eq 3 ] && [ "$np_patch" -ge 2 ]; }; }; } \
  || die "NotHoyo needs NotProton 1.3.2 or newer, and {1} is installed.
Update NotProton, then run this installer again." "$np_version"

# The release next to this script, or the latest one from GitHub.
older_ok=0
here=$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo .)
if [ -f "$here/plugins/nothoyo.conf" ]; then
  files=$here
  # A copy that came as a download is quarantined, and macOS won't run its Steam helper then.
  # Running this script means trusting it, so its own files are let through.
  xattr -dr com.apple.quarantine "$files" 2>/dev/null || true
  # An unzipped release may be out of date, so the player is offered the latest one.
  if [ "$plugin_only" = 0 ] && can_ask \
     && latest=$(sh "$files/plugins/nothoyo/nothoyo" update latest 2> /dev/null); then
    mine=$(cat "$files/plugins/nothoyo/VERSION")
    say ""
    say "NotHoyo {1} is available, and this installer has {2}." "${latest#v}" "$mine"
    if ask "Install {1} instead?" "${latest#v}"; then
      hand_over "$latest" || ask_no "NotHoyo {1} couldn't be downloaded. Install {2} anyway?" "${latest#v}" "$mine" \
        || stop "Nothing was changed."
    fi
    older_ok=1
  fi
else
  say "Downloading NotHoyo..."
  # Updates pass the zip they checked, and tests a zip of their own. Only local files are taken.
  case "${NOTHOYO_ZIP-}" in (file://*) release_zip=$NOTHOYO_ZIP ;; esac
  curl -fsSL "$release_zip" -o "$tmp/NotHoyo.zip" || die "Couldn't download NotHoyo.
Check your internet connection, then run this installer again."
  ditto -x -k "$tmp/NotHoyo.zip" "$tmp/release"
  files="$tmp/release/NotHoyo"
  [ -f "$files/plugins/nothoyo.conf" ] || die "The download doesn't look like a NotHoyo release."
fi

# Which NotHoyo was here before, if any, to say whether this installed, updated or kept it.
had=0
[ ! -f "$plugins/nothoyo.conf" ] || had=1
was=$(cat "$plugins/nothoyo/VERSION" 2> /dev/null || true)
release=$(cat "$files/plugins/nothoyo/VERSION" 2> /dev/null || true)
# An older release is only installed if the player agrees. If they just did above, they aren't asked again.
if [ "$older_ok" = 0 ] && [ -n "$was" ] && [ -n "$release" ] && [ "$was" != "$release" ] \
   && [ "$(printf '%s\n%s\n' "$was" "$release" | sort -V | tail -n 1)" = "$was" ]; then
  say ""
  say "NotHoyo {1} is installed, which is newer than this installer's {2}." "$was" "$release"
  ask_no "Install {1} anyway?" "$release" || stop "Nothing was changed, so NotHoyo {1} is still installed." "$was"
fi

# Built beside the old plugin and swapped in when complete. The conf goes last, so NotProton
# never sees it without its files.
mkdir -p "$plugins"
new="$plugins/nothoyo.new"
rm -rf "$new"
cp -R "$files/plugins/nothoyo" "$new"
if [ ! -d "$new/patch" ]; then
  old="$plugins/nothoyo/patch"
  # Kept only while every file still matches what was downloaded, so a deleted or damaged one
  # comes back on the next run.
  if [ "$(cat "$old/release-sha256" 2>/dev/null || true)" = "$patch_sha256" ] \
     && (cd "$old" && shasum -a 256 --status -c files-sha256) 2> /dev/null; then
    cp -R "$old" "$new/patch"
  else
    say "Downloading the plugin..."
    curl -fsSL "$patch_zip" -o "$tmp/patch.zip" || { rm -rf "$new"; die "Couldn't download the plugin.
Check your internet connection, then run this installer again."; }
    [ "$(shasum -a 256 "$tmp/patch.zip" | cut -d' ' -f1)" = "$patch_sha256" ] \
      || { rm -rf "$new"; die "The plugin download isn't the expected file, so nothing was changed."; }
    ditto -x -k "$tmp/patch.zip" "$new/patch"
    printf '%s\n' "$patch_sha256" > "$new/patch/release-sha256"
    (cd "$new/patch" && shasum -a 256 jadeite.exe launcher_payload.dll game_payload.dll > files-sha256) \
      || { rm -rf "$new"; die "The plugin download isn't the expected file, so nothing was changed."; }
  fi
  # A kept copy is the pinned release too, so this also covers installs from before the version was saved.
  printf '%s\n' "$patch_version" > "$new/patch/version"
fi
# Moving the old one aside first means its files are only missing for as long as the two
# renames take.
rm -rf "$plugins/nothoyo.old"
[ ! -d "$plugins/nothoyo" ] || mv "$plugins/nothoyo" "$plugins/nothoyo.old"
mv "$plugins/nothoyo.new" "$plugins/nothoyo"
rm -rf "$plugins/nothoyo.old"
# The translations NotProton shows in the player's language. Ones this release no longer ships are removed.
rm -rf "$plugins/translations/nothoyo"
if [ -d "$files/plugins/translations/nothoyo" ]; then
  mkdir -p "$plugins/translations"
  cp -R "$files/plugins/translations/nothoyo" "$plugins/translations/"
fi
cp "$files/plugins/nothoyo.conf" "$plugins/nothoyo.conf"
now=$(cat "$plugins/nothoyo/VERSION" 2> /dev/null || true)
if [ "$had" = 0 ]; then
  say "NotHoyo {1} has been installed." "$now"
elif [ "$was" = "$now" ]; then
  say "NotHoyo {1} has been reinstalled." "$now"
elif [ -n "$was" ]; then
  say "NotHoyo has been updated from {1} to {2}." "$was" "$now"
else
  say "NotHoyo has been updated to {1}." "$now"
fi
nothoyo="$plugins/nothoyo/nothoyo"

[ "$plugin_only" = 0 ] || exit 0

# --- Optional: HoYoPlay as a Steam shortcut -----------------------------------------------

helper="$files/plugins/nothoyo/nothoyo-steam"

# China's HoYoPlay gets a shortcut and prefix of its own, under its own name, so it can sit
# beside the global one.
[ "$region" != cn ] || name="米哈游启动器"

# The Steam account that signed in last. Newer Steam leaves out MostRecent, so fall back to
# the newest sign-in.
user=$(awk '
  /^\t"[0-9]+"$/ { gsub(/[\t"]/, ""); id = $0 }
  /"MostRecent"[ \t]+"1"/ { recent = id }
  /"timestamp"/ { gsub(/[^0-9]/, "", $2); if ($2 + 0 > newest) { newest = $2 + 0; latest = id } }
  END { print (recent != "" ? recent : latest) }
' "$steam/config/loginusers.vdf" 2>/dev/null || true)
[ -n "$user" ] && user=$((user - steam_id_base))
if [ -z "$user" ] || [ ! -d "$steam/userdata/$user" ]; then
  say ""
  say "Couldn't find your Steam account, so {1} wasn't added to Steam." "$name"
  exit 0
fi
config="$steam/userdata/$user/config"

# Without --cn or --global, it goes by the Mac's region: China's on Macs set to mainland China,
# otherwise the global one.

# Whether the HoYoPlay shortcut with id $1 is for the region asked for, by its prefix's registry.
# It matches if HoYoPlay isn't installed there yet, or if no region was asked for.
for_region() {
  [ -f "$steam/steamapps/compatdata/$1/pfx/user.reg" ] || return 0
  case "$region" in
    cn) is_cn "$1" ;;
    global) grep -q '^\[Software\\\\Cognosphere\\\\HYP\\\\1_' "$steam/steamapps/compatdata/$1/pfx/user.reg" ;;
  esac
}

# When HoYoPlay is already a shortcut, skip its setup but still add shortcuts for any games
# installed since. It's found by name, or by NotHoyo being on for it if it was renamed.
find_hoyo() {
  "$helper" find-shortcut "$config/shortcuts.vdf" "$name" 2> /dev/null && return
  "$helper" shortcuts "$config/shortcuts.vdf" 2> /dev/null | awk -F '\t' '
    $2 ~ /\/launcher\.exe$/ && (" " $3 " ") ~ / NOTPROTON_NOTHOYO_HOYOPLAY=1 / { print $1 }' \
    | while read -r id; do for_region "$id" && { echo "$id"; break; }; done
}
have_hoyoplay=0
hoyo_id=$(find_hoyo || true)
by_region=0
if [ -z "$hoyo_id" ] && [ -z "$region" ]; then
  case "$(defaults read -g AppleLocale 2> /dev/null)" in
    *_CN | *_CN@*)
      region=cn
      name="米哈游启动器"
      by_region=1 ;;
  esac
fi
# One found without a region asked for may be China's, which then gets its own name and setup.
if [ -n "$hoyo_id" ] && [ -z "$region" ] \
   && is_cn "$hoyo_id"; then
  region=cn
  name="米哈游启动器"
fi
if [ -n "$hoyo_id" ]; then
  have_hoyoplay=1
  say ""
  say "You already have a {1} shortcut, so it's kept.
Checking {1} and your games..." "$name"
elif [ "$picked" = 0 ]; then
  say ""
  # HoYoPlay can be installed already, in its default folder (China's has its own), from a setup
  # that couldn't add it to Steam, such as when Steam was left open.
  early="$steam/steamapps/compatdata/$("$helper" shortcut-id \
    "$steam/steamapps/compatdata/APPID/pfx/drive_c/Program Files/HoYoPlay/launcher.exe" "$name")"
  if [ -f "$early/pfx/drive_c/Program Files/HoYoPlay/launcher.exe" ] \
     || [ -f "$early/pfx/drive_c/Program Files/miHoYo Launcher/launcher.exe" ]; then
    say "{1} is installed, but isn't in your Steam library yet." "$name"
    question="Add it to Steam now?"
  else
    say "NotHoyo can also install {1} and add it to Steam." "$name"
    question="Install it now?"
  fi
  if [ "$by_region" = 1 ]; then
    say ""
    say "As this Mac's region is mainland China, this is China's HoYoPlay, 米哈游启动器.
For the global HoYoPlay, run this again with --global."
  fi
  if [ "$question" = "Add it to Steam now?" ]; then
    ask "Add it to Steam now?" || exit 0
  else
    ask "Install it now?" || exit 0
  fi
fi

# The NotProton tool to use, picked the way the games' are, CrossArch first.
tools="$steam/compatibilitytools.d"
tab=$(printf '\t')
picked=$(sh "$nothoyo" pick launcher.exe 2>/dev/null || true)
tool=${picked%%"$tab"*}
[ -n "$tool" ] && [ -x "$tools/$tool/run" ] || die "NotProton's Steam Play tool couldn't be found.
Open NotProton once, then run this installer again."
picked=${picked#*"$tab"}
emu=${picked%%"$tab"*}
hoyo_opts=${picked#*"$tab"}

compatdata="$steam/steamapps/compatdata"
exe="$compatdata/APPID/pfx/drive_c/Program Files/HoYoPlay/launcher.exe"
appid=$("$helper" shortcut-id "$exe" "$name")
# An existing shortcut keeps its own id, and with it its prefix.
[ "$have_hoyoplay" = 0 ] || appid=$hoyo_id
prefix="$compatdata/$appid"
exe="$prefix/pfx/drive_c/Program Files/HoYoPlay/launcher.exe"

# HoYoPlay's launcher.exe: where it installs by default, where its registry says it went (anywhere,
# as Z: is the Mac's /), or next to the version folder holding HYP.exe.
find_launcher() {
  [ -f "$exe" ] && return 0
  dir=$(sh "$nothoyo" hoyoplay-dir "$prefix/pfx" 2>/dev/null || true)
  if [ -n "$dir" ] && [ -f "$dir/launcher.exe" ]; then
    exe="$dir/launcher.exe"
    return 0
  fi
  found=$(find "$prefix/pfx/drive_c" -maxdepth 6 -path '*/HYP.exe' 2>/dev/null | head -n 1 || true)
  [ -n "$found" ] && [ -f "$(dirname "$(dirname "$found")")/launcher.exe" ] || return 1
  exe="$(dirname "$(dirname "$found")")/launcher.exe"
}

# An existing shortcut starts from where it points, a new one from HoYoPlay's default folder.
shortcut_exe=""
if [ "$have_hoyoplay" = 1 ]; then
  shortcut_exe=$("$helper" shortcuts "$config/shortcuts.vdf" | awk -F '\t' -v id="$hoyo_id" '$1 == id { print $2; exit }')
  exe=$shortcut_exe
fi

# Same prefix every time, so an earlier HoYoPlay may still be there. Without its prefix it has lost its
# settings, so it counts as gone. Installing over it only happens with --reinstall or the menu.
installed=0
[ -d "$prefix/pfx" ] && find_launcher && installed=1
if [ "$installed" = 0 ] || [ "$reinstall" = 1 ]; then
  # Setup can't install over a HoYoPlay that's running.
  if [ "$installed" = 1 ] && ps -axo command= | grep -F "waitforexitandrun $exe" | grep -vq grep; then
    die "Quit {1} first, then try again." "$name"
  fi
  if [ "$installed" = 0 ] && [ "$have_hoyoplay" = 1 ]; then
    [ "$repair" = 0 ] || die "{1} isn't installed any more, so its games can't be repaired.
Run this installer again and choose Reinstall {1}." "$name"
    say ""
    say "Your {1} shortcut is in Steam, but {1} itself isn't installed any more." "$name"
    ask "Install {1} again?" "$name" || exit 0
  fi
  say ""
  say "Downloading {1}..." "$name"
  sh "$nothoyo" hoyoplay download "${region:-global}" "$tmp/HoYoPlaySetup.exe" \
    || die "Couldn't download {1}.
Check your internet connection, then run this installer again." "$name"
  say ""
  say "Starting {1}'s installer..." "$name"
  say ""
  if [ "$have_hoyoplay" = 1 ]; then
    say "It can take a minute or two for the window to appear.
Once it opens, proceed with the installation.
Afterwards the installer will close by itself."
  else
    say "It can take a minute or two for the window to appear.
Once it opens, proceed with the installation.
Afterwards the installer will close and {1} will be added to Steam." "$name"
  fi
  sh "$nothoyo" hoyoplay setup "$prefix" "$tools/$tool/run" "$emu" "$tmp/HoYoPlaySetup.exe"
  find_launcher || die "{1} didn't finish installing. Run this installer again to retry." "$name"
  say ""
  say "{1} is installed." "$name"
fi

# Games already in Steam start downloading XXMI in the background. It stays off until the player
# turns it on, and games added below get theirs as they're added.
xxmi_exes=$(xxmi_games)
# One exe per line, and the paths have spaces.
old_ifs=$IFS
IFS='
'
set -f
# shellcheck disable=SC2086
[ -z "$xxmi_exes" ] || sh "$nothoyo" xxmi get $xxmi_exes
set +f
IFS=$old_ifs

# Nothing to add, remove, move or reset, for this HoYoPlay or the other region's, so Steam can stay open.
if [ "$have_hoyoplay" = 1 ] && [ "$exe" = "$shortcut_exe" ] && [ "$repair" = 0 ] \
   && sh "$nothoyo" sync check "$(dirname "$exe")"; then
  say ""
  say "Your games are already in Steam, so nothing needs changing."
  exit 0
fi

say ""
# HoYoPlay is installed by now, so running this again finds it without downloading anything.
if [ "$have_hoyoplay" = 0 ]; then
  close_steam "Steam needs to close to add {1} to your library. It will reopen afterwards.
If you keep it open, you'll need to run this installer again later to finish." "$name" \
    || stop "When you're ready, quit Steam and run this installer again to add {1}
to your library. It won't download {1} again." "$name"
else
  close_steam "Steam needs to close to update your library. It will reopen afterwards.
If you keep it open, you'll need to run this installer again later to finish." \
    || stop "Nothing was changed. When you're ready, quit Steam and run this installer
again to update your library."
fi

for f in "$config/shortcuts.vdf" "$steam/config/config.vdf"; do
  [ -f "$f" ] && cp "$f" "$f.before-nothoyo"
done
if [ "$have_hoyoplay" = 0 ]; then
  "$helper" add-shortcut "$config/shortcuts.vdf" "$appid" "$name" "$exe" "$(dirname "$exe")" \
    "$hoyo_opts" || die "Couldn't add {1} to Steam." "$name"
  # The overlay's pop-up would cover Start Game for a moment, so it's turned off.
  "$helper" set-overlay "$config/localconfig.vdf" "$appid" off || true
  "$helper" set-tool "$steam/config/config.vdf" "$appid" "$tool" \
    || say "Couldn't set {1} to use {2}. Pick it under Properties > Compatibility in Steam." "$name" "$tool"
  say "{1} has been successfully added to your Steam Library, with NotHoyo enabled." "$name"
elif [ "$exe" != "$shortcut_exe" ]; then
  "$helper" set-shortcut "$config/shortcuts.vdf" "$appid" Exe "\"$exe\"" \
    && "$helper" set-shortcut "$config/shortcuts.vdf" "$appid" StartDir "\"$(dirname "$exe")\"" \
    && say "Your {1} shortcut now points to {2}." "$name" "$(dirname "$exe")"
fi
# One repair resets every NotHoyo shortcut, the other HoYoPlays' ones included.
if [ "$repair" = 1 ]; then
  sh "$nothoyo" sync repair "$(dirname "$exe")" || say "Couldn't reset the shortcuts."
  gapped=0
fi

# One shortcut per installed game, each with its own prefix while its files stay in HoYoPlay's,
# and HoYoPlay's artwork. NotHoyo keeps them in step from then on, for each HoYoPlay.
sh "$nothoyo" sync apply "$(dirname "$exe")" || say "Couldn't add the games to Steam."
gapped=0
# Opens a new Steam, since right after it quits, macOS can still hand the request to the old one.
[ "$was_running" = 0 ] || open -n -a Steam
# After a first setup, the installer's menu, so players see what else it does. Without anyone to
# answer it, just a note. --yes skips it too, but tests answer it with NOTHOYO_MENU_ANSWER anyway.
if [ "$have_hoyoplay" = 0 ]; then
  say ""
  if { [ "$yes" = 0 ] && { : < /dev/tty; } 2> /dev/null; } || [ -n "${NOTHOYO_MENU_ANSWER-}" ]; then
    [ "$back" = 1 ] \
      || say "Here's what the installer can do from now on. Run it again any time to come back here."
    : > "$tmp/first-setup"
    exit 0
  fi
  say "Run this installer again any time to update NotHoyo, reinstall HoYoPlay,
repair your Steam shortcuts, save your logs for a bug report, or uninstall."
fi
}

# With no options, or only --cn or --global, the menu comes first once there's something set up. It
# comes back after everything picked from it and after NotHoyo is first installed, until the player
# quits.
asked_region=$region
while :; do
  shown=0
  if [ "$options" = 0 ] && [ -z "$handed" ] && menu; then
    shown=1
  elif [ "$back" = 1 ]; then
    exit "$status"
  fi
  # Set apart from any if or ||, which would turn set -e off inside it.
  set +e
  (
    trap 'echo "$gapped" > "$tmp/gapped"' EXIT
    set -e
    job
  )
  status=$?
  set -e
  # A newer installer took over and has already shown its own menu.
  [ ! -f "$tmp/handed-over" ] || exit "$status"
  [ "$shown" = 1 ] || [ -f "$tmp/first-setup" ] \
    || { [ "$options" = 0 ] && [ -f "$plugins/nothoyo/nothoyo" ]; } || exit "$status"
  # An uninstall leaves a copy of the translations here for the menu.
  files=""
  [ ! -d "$tmp/words" ] || files="$tmp/words"
  gapped=$(cat "$tmp/gapped")
  handed="" back=1 options=0 reinstall=0 repair=0 prefixes=0 mods=0 logs=0 uninstall=0 picked=0 region=$asked_region
done
