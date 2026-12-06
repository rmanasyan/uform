#!/bin/sh
# Leak check for the exported agent logs and the tracked files.
#
#   scripts/check_logs_clean.sh           agent-logs/ (when present) with every
#                                         rule, and the tracked files with the
#                                         identity rules
#   scripts/check_logs_clean.sh PATH...   these files and dirs with every rule
#
# Prints `path:line: pattern-name` for each hit and exits 1, or exits 0 when
# clean. It never prints what matched, so a hit can't leak into a terminal or
# a CI log. Each pattern looks for what the rule of the same name in
# scripts/export_agent_logs.exs would have left behind. The markers that rule
# writes ([redacted], [redacted-token], [email], [account-id], [name], ~, -~-
# and user) never match.
#
# The identity comes from the environment at run time, never from this file:
#   name   $LEAK_CHECK_NAME, else `git config user.name`, else the last
#          commit's author
#   email  $LEAK_CHECK_EMAIL, else `git config user.email`, else the last
#          commit's author email (only its GitHub id is used on the logs)
#   user   the basename of $HOME; as a bare word it's checked only when $HOME
#          is under /Users/, because CI's user, `runner`, is an ordinary word
#
# The logs are JSON, so most patterns run on a decoded copy of each file:
# escaped quotes become plain quotes and every other escape (\n, \t, \\,
# \uXXXX, ...) becomes a space, line for line, so a name after `\n` still
# reads as a word. The image and signature patterns run on the raw file,
# because they look for real JSON keys, not for text that quotes them.

set -u
export LC_ALL=C

work=$(mktemp -d "${TMPDIR:-/tmp}/check_logs_clean.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
trap 'exit 2' HUP INT TERM
: >"$work/hits"

W='[^A-Za-z0-9_]'

# An ERE that matches the text literally.
ere() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'; }

git_value() { git config "$1" 2>/dev/null || git log -1 --format="$2" 2>/dev/null; }

name=${LEAK_CHECK_NAME:-$(git_value user.name %an)}
email=$(printf '%s' "${LEAK_CHECK_EMAIL:-$(git_value user.email %ae)}" | tr 'A-Z' 'a-z')

user=${HOME:-}
user=${user%/}
user=${user##*/}
case $user in '' | . | .. | *[!A-Za-z0-9._-]*) user= ;; esac
user_re=$(ere "$user")
case ${HOME:-} in /Users/*) bare_user=$user ;; *) bare_user= ;; esac

github_id=
case $email in
*@users.noreply.github.com)
  github_id=${email%%+*}
  case $github_id in '' | *[!0-9]*) github_id= ;; esac
  ;;
esac

# The full name (when it has two or more words) and each word of 3 or more
# characters, as whole words. name_words, one per line, feeds the screen.
nl='
'
set -f
full= parts= words=0 name_words=
for word in $name; do
  w=$(ere "$word")
  full=${full:+$full[[:space:]]+}$w
  words=$((words + 1))
  name_words=${name_words:+$name_words$nl}$word
  if [ ${#word} -ge 3 ]; then parts=${parts:+$parts|}$w; fi
done
set +f
[ "$words" -gt 1 ] || full=
alts=$full
[ -z "$parts" ] || alts=${alts:+$alts|}$parts
name_re=
[ -z "$alts" ] || name_re="(^|$W)($alts)($W|\$)"

# prepare RAW-LIST LIST: keep the text files, and write the decoded copy of
# the Nth one to LIST.d/N.
prepare() {
  : >"$2"
  mkdir "$2.d"
  [ -s "$1" ] || return 0
  tr '\n' '\0' <"$1" | xargs -0 grep -Il '' 2>/dev/null >"$2"
  i=0
  while IFS= read -r f; do
    i=$((i + 1))
    sed -E 's#\\+"#"#g; s#\\(\\|/|[bfnrt]|u[0-9A-Fa-f]{4})# #g' "$f" >"$2.d/$i"
  done <"$2"
}

# paths VIEW LIST: NUL-separated, the listed files (raw) or their decoded
# copies (dec).
paths() {
  i=0
  while IFS= read -r f; do
    i=$((i + 1))
    if [ "$1" = raw ]; then printf '%s\n' "$f"; else printf '%s\n' "$2.d/$i"; fi
  done <"$2" | tr '\n' '\0'
}

# scan NAME VIEW LIST FLAGS ERE [FILTER [SCREEN]]: record `path:line: NAME`
# for each line of the listed files where the ERE matches and FILTER (reading
# `path:line:match` lines) keeps a match. VIEW is dec or raw. BSD grep is slow
# on long lines for patterns that don't start with a literal, so those get a
# SCREEN: a cheaper pass over all the files at once that finds every hit the
# ERE would (and maybe more). Only when it finds something does the ERE run.
scan() {
  [ -s "$3" ] || return 0
  if [ -n "${7:-}" ]; then
    # head stops reading at the first line, so cat may die of SIGPIPE.
    [ -n "$(paths "$2" "$3" | xargs -0 cat 2>/dev/null | $7 | head -n 1)" ] || return 0
  fi
  paths "$2" "$3" |
    xargs -0 grep -HnoE $4 -e "$5" 2>/dev/null |
    ${6:-cat} |
    cut -d: -f1-2 |
    while IFS= read -r hit; do
      file=${hit%:*}
      [ "$2" = raw ] || file=$(sed -n "${file##*/}p" "$3")
      printf '%s:%s: %s\n' "$file" "${hit##*:}" "$1"
    done >>"$work/hits"
}

token_filter() {
  grep -E '[A-Z][^:]*$' | grep -E '[a-z][^:]*$' | grep -E '[0-9][^:]*$' |
    grep -vE ':(toolu_|srvtoolu_|msg_|req_|call_)[^:]*$'
}

email_filter() { grep -viE ':noreply@anthropic\.com$|@example\.(com|org|net)$'; }

# Screens: each pattern can't span the characters its screen splits on.
token_screen() {
  tr -cs 'A-Za-z0-9_-' '\n' | awk 'length >= 32' | grep '[A-Z]' | grep '[a-z]' | grep '[0-9]' |
    grep -vE '^(toolu_|srvtoolu_|msg_|req_|call_)'
}

email_screen() {
  tr -cs 'A-Za-z0-9._%+@-' '\n' | grep -F @ |
    grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' |
    grep -viE '^noreply@anthropic\.com$|@example\.(com|org|net)$'
}

url_screen() { tr -s '[:space:]"' '\n' | grep -E '://[^/:@]+:[^/@]+@'; }

assignment_screen() {
  grep -E "(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=[^][\$<[:space:]\"']"
}

name_screen() { grep -iF "$name_words"; }
user_screen() { grep -F -e "$user"; }
github_screen() { grep -F -e "$github_id"; }

# Each rule runs as a background job; the caller waits for them all.
identity_rules() {
  [ -z "$github_id" ] ||
    scan github-id dec "$1" '' "(^|$W)$github_id($W|\$)" cat github_screen &
  [ -z "$user" ] ||
    scan home-path dec "$1" '' "/(Users|home)/$user_re($W|\$)|-Users-$user_re-" &
  [ -z "$name_re" ] || scan owner-name dec "$1" -i "$name_re" cat name_screen &
  [ -z "$bare_user" ] ||
    scan username dec "$1" '' "(^|$W)$user_re($W|\$)" cat user_screen &
  scan account-id dec "$1" -i '(account|organization)_?(uuid|id)"[[:space:]]*:[[:space:]]*"[^]["]' &
}

full_rules() {
  scan anthropic-key dec "$1" '' 'sk-ant-[A-Za-z0-9_-]{10,}' &
  scan url-credentials dec "$1" '' \
    '[a-z][a-z0-9+.-]*://[^/[:space:]:@"]+:[^/[:space:]@"]+@' cat url_screen &
  scan secret-assignment dec "$1" '' \
    "(^|$W)[A-Z0-9_]*(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=[^][\$<[:space:]\"']" \
    cat assignment_screen &
  scan secret-json-field dec "$1" -i '(password|secret|token|api[_-]?key)"[[:space:]]*:[[:space:]]*"[^]["]' &
  scan webhook-path dec "$1" '' '/api/deploy/[A-Za-z0-9_-]{8,}' &
  scan token dec "$1" '' '[A-Za-z0-9_-]{32,}' token_filter token_screen &
  scan email dec "$1" '' '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' email_filter email_screen &
  identity_rules "$1"
  scan image raw "$1" '' '"type"[[:space:]]*:[[:space:]]*"image"|data:image/|iVBORw0KGgo|/9j/4AAQ' &
  scan signature raw "$1" '' '"signature"[[:space:]]*:' &
}

# The tracked files get the identity rules, plus the owner's own address.
tracked_rules() {
  identity_rules "$1"
  [ -z "$email" ] || scan email dec "$1" -i "$(ere "$email")" &
}

: >"$work/full.raw"
: >"$work/tracked.raw"
if [ $# -eq 0 ]; then
  if root=$(git rev-parse --show-toplevel 2>/dev/null); then
    cd "$root" || exit 2
    git ls-files -z | tr '\0' '\n' | grep -v '^agent-logs/' >"$work/tracked.raw"
  fi
  if [ -d agent-logs ]; then find agent-logs -type f >"$work/full.raw"; fi
else
  for path in "$@"; do
    if [ -d "$path" ]; then
      find "$path" -type f
    elif [ -f "$path" ]; then
      printf '%s\n' "$path"
    else
      echo "check_logs_clean: no such file or directory: $path" >&2
      exit 2
    fi
  done >"$work/full.raw"
fi

prepare "$work/full.raw" "$work/full"
prepare "$work/tracked.raw" "$work/tracked"
full_rules "$work/full"
tracked_rules "$work/tracked"
wait

if [ -s "$work/hits" ]; then
  sort -t: -k1,1 -k2,2n -k3 -u "$work/hits"
  exit 1
fi
exit 0
