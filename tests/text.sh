#!/bin/sh
# NotHoyo's own words: nothoyo text picking a translation by the Mac's languages, the installer
# saying things through it, and the shipped translations keeping up with the code.
set -u
suite=text
. "$(dirname "$0")/lib.sh"

nothoyo="$root/tools/nothoyo"
shipped="$root/plugin/translations/nothoyo"
tr="$work/translations"
mkdir -p "$tr"

cat > "$tr/fr.po" <<'EOF'
msgid ""
msgstr ""
"Content-Type: text/plain; charset=UTF-8\n"

#: tools/nothoyo
msgid "Blocked."
msgstr "Bloqués."

#, fuzzy
msgid "Later"
msgstr "Plus tard"

msgid ""
"NotHoyo {1} is available. You have {2}.\n"
"\n"
"{3}"
msgstr ""
"NotHoyo {1} est disponible. Vous avez la {2}.\n"
"\n"
"{3}"

msgid "Your {1} shortcut now points to {2}."
msgstr "Le raccourci vers {2} est celui de {1}, avec des \"guillemets\"."

msgid "Not translated yet."
msgstr ""
EOF
printf 'msgid "Blocked."\nmsgstr "Bloqueados."\n' > "$tr/pt-BR.po"
printf 'msgid "Blocked."\nmsgstr "Blokkert."\n' > "$tr/nb.po"
printf 'msgid "Blocked."\nmsgstr "已屏蔽。"\n' > "$tr/zh-Hans.po"
printf 'msgid "Blocked."\nmsgstr "已封鎖。"\n' > "$tr/zh-Hant.po"
printf 'msgid "Blocked."\nmsgstr "已封鎖（香港）。"\n' > "$tr/zh-Hant-HK.po"
# Template and .lang files aren't translations.
printf 'msgid "Blocked."\nmsgstr "nope"\n' > "$tr/de.pot"
printf '[NOTPROTON_NOTHOYO_HOYOPLAY]\nlabel = nope\n' > "$tr/de.lang"

# says <languages> <message> [value ...]
says() {
  langs=$1
  shift
  NOTHOYO_LANGUAGES=$langs NOTHOYO_TRANSLATIONS=$tr sh "$nothoyo" text "$@"
}

echo "== picking a language"
same "English" "Blocked." "$(says en Blocked.)"
same "a language with a translation" "Bloqués." "$(says fr Blocked.)"
same "by its region's language" "Bloqués." "$(says fr-CA Blocked.)"
same "the first with a translation" "Bloqués." "$(says "de fr pt-BR" Blocked.)"
same "with its region" "Bloqueados." "$(says pt-BR Blocked.)"
same "but not another region's" "Blocked." "$(says pt-PT Blocked.)"
same "in any case" "Bloqueados." "$(says pt_br Blocked.)"
same "English ends the search" "Blocked." "$(says "en-GB fr" Blocked.)"
same "none at all is English" "Blocked." "$(says "" Blocked.)"
same "Norwegian by either name" "Blokkert." "$(says no Blocked.)"
same "templates and .lang files are skipped" "Blocked." "$(says de Blocked.)"
same "Simplified Chinese by script" "已屏蔽。" "$(says zh-Hans-CN Blocked.)"
same "or the mainland" "已屏蔽。" "$(says zh-CN Blocked.)"
same "or Singapore" "已屏蔽。" "$(says zh-SG Blocked.)"
same "or plain Chinese" "已屏蔽。" "$(says zh Blocked.)"
same "Traditional for Taiwan" "已封鎖。" "$(says zh-TW Blocked.)"
same "and Macau" "已封鎖。" "$(says zh-Hant-MO Blocked.)"
same "Hong Kong's own first" "已封鎖（香港）。" "$(says zh-HK Blocked.)"
rm "$tr/zh-Hans.po"
same "never across scripts" "Blocked." "$(says zh-Hans-CN Blocked.)"
same "or to plain Chinese" "Blocked." "$(says zh Blocked.)"

echo "== translating"
same "a fuzzy entry stays English" "Later" "$(says fr Later)"
same "so does an empty one" "Not translated yet." "$(says fr "Not translated yet.")"
same "one not there at all" "Cancel" "$(says fr Cancel)"
same "values move with the translation" 'Le raccourci vers /a b est celui de HoYoPlay, avec des "guillemets".' \
  "$(says fr "Your {1} shortcut now points to {2}." HoYoPlay "/a b")"
same "over several lines" "NotHoyo 1.2 est disponible. Vous avez la 1.1.

Notes" "$(says fr "NotHoyo {1} is available. You have {2}.

{3}" 1.2 1.1 Notes)"
same "an empty value leaves nothing" "NotHoyo 1.2 est disponible. Vous avez la 1.1." \
  "$(says fr "NotHoyo {1} is available. You have {2}.

{3}" 1.2 1.1 "")"
same "values aren't filled in twice" 'a {2} \n b' "$(says en "a {1} b" '{2} \n' x)"
same "a missing value stays as it is" "a x {2}" "$(says en "a {1} {2}" x)"
same "values end at --" "a x {2}" "$(says en "a {1} {2}" x -- Cancel)"

echo "== the installer"
home="$work/home"
mkdir -p "$home"
same "before NotHoyo is there, English with its values" \
  "nothoyo.sh doesn't know --nope. Run it with --help to see what it can do." \
  "$(HOME=$home sh "$root/nothoyo.sh" --nope 2>&1)"
plugins="$home/Library/Application Support/notproton/plugins"
mkdir -p "$plugins/nothoyo" "$plugins/translations"
cp "$nothoyo" "$plugins/nothoyo/"
cp -R "$shipped" "$plugins/translations/"
same "after, through nothoyo" "nothoyo.sh 不认识 --nope。使用 --help 运行可查看所有功能。" \
  "$(HOME=$home NOTHOYO_LANGUAGES=zh-Hans sh "$root/nothoyo.sh" --nope 2>&1)"
check "its help too" sh -c 'HOME="$1" NOTHOYO_LANGUAGES=zh-Hant sh "$2" --help | grep -q "^  nothoyo.sh --repair      *將 NotHoyo"' \
  - "$home" "$root/nothoyo.sh"
printf '#!/bin/sh\nexit 2\n' > "$plugins/nothoyo/nothoyo"
same "and English from an older nothoyo" \
  "nothoyo.sh doesn't know --nope. Run it with --help to see what it can do." \
  "$(HOME=$home NOTHOYO_LANGUAGES=zh-Hans sh "$root/nothoyo.sh" --nope 2>&1)"

echo "== the shipped translations"
perl "$root/tools/pot" "$root" > "$work/nothoyo.pot"
check "the template is up to date (make pot)" cmp -s "$work/nothoyo.pot" "$shipped/nothoyo.pot"

# Prints a problem per line: a message the code doesn't have, one not translated, or one whose
# translation has different {1}, {2} and so on.
po_problems() {
  /usr/bin/perl -CSD -e '
    sub entries {
      my %e; my ($id, $str, $part, $fuzzy) = ("", "", "", 0);
      my $keep = sub { $e{$id} = $fuzzy ? "" : $str if $part eq "str" && $id ne ""; ($part, $fuzzy) = ("", 0) if $part eq "str"; };
      open my $f, "<", $_[0] or die;
      while (<$f>) {
        chomp;
        my $s = /"(.*)"\s*$/ ? $1 : "";
        $s =~ s/\\(.)/$1 eq "n" ? "\n" : $1/ge;
        if (/^msgid /) { $keep->(); ($part, $id) = ("id", $s) }
        elsif (/^msgstr /) { ($part, $str) = ("str", $s) }
        elsif (/^"/) { $part eq "id" ? ($id .= $s) : ($str .= $s) }
        else { $keep->(); $fuzzy = 1 if /^#,.*fuzzy/ }
      }
      $keep->();
      return %e;
    }
    my %pot = entries($ARGV[0]);
    my %po = entries($ARGV[1]);
    my $ph = sub { join " ", sort $_[0] =~ /\{\d+\}/g };
    for (sort keys %po) { print "not in the code: $_\n" unless exists $pot{$_} }
    for (sort keys %pot) {
      if (($po{$_} // "") eq "") { print "not translated: $_\n" }
      elsif ($ph->($_) ne $ph->($po{$_})) { print "different values: $_\n" }
    }' "$work/nothoyo.pot" "$1"
}
for po in "$shipped"/*.po; do
  problems=$(po_problems "$po")
  same "$(basename "$po") has every message, and nothing else" "" "$problems"
done
same "and they're both there" "zh-Hans.po zh-Hant.po" "$(cd "$shipped" && echo *.po)"

# Each .lang has a section for every row, so no row is left in English.
rows() { grep -o '^\[[A-Z0-9_]*\]' "$1" | sort; }
for lang in "$shipped"/*.lang; do
  same "${lang##*/} translates every row" "$(rows "$root/plugin/nothoyo.conf")" "$(rows "$lang")"
done

finish
