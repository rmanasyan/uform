#!/bin/sh
# Leak check for the exported agent logs and the tracked files.
#
#   scripts/check_logs_clean.sh            agent-logs/ (when present) with
#                                          every rule, and the tracked files
#                                          with the identity rules
#   scripts/check_logs_clean.sh --tracked  only the tracked files
#   scripts/check_logs_clean.sh PATH...    these files and dirs, every rule
#
# Exit 0: clean. Exit 1: hits, one `path:line: pattern-name` per line; it
# never prints what matched, so a hit can't leak into a terminal or a CI log.
# Exit 2: a bad argument, or a scan that failed. It fails closed: an
# unreadable file or a grep error is never read as clean, and with every rule
# each file is scanned, a file with a NUL byte being a hit of its own
# (`path:0: binary`).
#
# Each pattern looks for what the rule of the same name in
# scripts/export_agent_logs.exs would have left behind. The markers it writes
# ([redacted], [redacted-token], [email], [account-id], [hostname], [name],
# ~, -~- and user) and the placeholders it keeps ($VAR, ${...}, <...>, empty
# values) never match.
#
# The identity comes from the environment at run time, never from this file:
#   name      $LEAK_CHECK_NAME, else `git config user.name`, else the last
#             commit's author
#   email     $LEAK_CHECK_EMAIL, else `git config user.email`, else the last
#             commit's author email (on the logs only its GitHub id is used)
#   hostname  $LEAK_CHECK_HOSTNAME, else `scutil --get LocalHostName`, else
#             `hostname`; skipped when shorter than 4 characters or localhost
#   user      the basename of $HOME; as a bare word it's checked only when
#             $HOME is under /Users/, because CI's user, `runner`, is an
#             ordinary word
#
# The logs are JSON, so most patterns run on a decoded copy of each file:
# escaped quotes become plain quotes and every other escape (\n, \t, \\,
# \uXXXX, ...) becomes a space, line for line, so a name after `\n` still
# reads as a word. The image and signature patterns run on the raw file,
# because they look for real JSON keys, not for text that quotes them.

set -u
export LC_ALL=C

usage() {
  echo "usage: scripts/check_logs_clean.sh [--tracked | PATH...]" >&2
  exit 2
}

case ${1:-} in
--tracked) [ $# -eq 1 ] || usage ;;
-*) usage ;;
esac

work=$(mktemp -d "${TMPDIR:-/tmp}/check_logs_clean.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
trap 'exit 2' HUP INT TERM
: >"$work/hits"
: >"$work/errors"
: >"$work/expected"

W='[^A-Za-z0-9_]'
# An opening quote, and the first character of a secret's value when it isn't
# a placeholder, an empty value or a marker.
Q="[\"']"
V="[^][\$<{=&,;)}*[:space:]\"']"

# An ERE that matches the text literally.
ere() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'; }
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

git_value() { git config "$1" 2>/dev/null || git log -1 --format="$2" 2>/dev/null; }

name=${LEAK_CHECK_NAME:-$(git_value user.name %an)}
email=$(lower "${LEAK_CHECK_EMAIL:-$(git_value user.email %ae)}")
host=${LEAK_CHECK_HOSTNAME:-$(scutil --get LocalHostName 2>/dev/null || hostname 2>/dev/null)}
case $(lower "$host") in localhost | localhost.*) host= ;; esac
[ ${#host} -ge 4 ] || host=
host_re=$(ere "$host")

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

# prepare full|tracked RAW-LIST LIST: write the files to scan to LIST and the
# decoded copy of the Nth one to LIST.d/N. With every rule (full), each file
# is scanned and one with a NUL byte is also a hit; the copy reads NULs as
# spaces. The tracked files skip binaries (fonts, images).
prepare() {
  : >"$3"
  mkdir "$3.d" || return
  [ -s "$2" ] || return 0
  if [ "$1" = full ]; then
    cp "$2" "$3"
    # grep -I lists neither binary nor empty files as text: the non-empty
    # ones left over are binary.
    tr '\n' '\0' <"$2" | xargs -0 grep -Il '' | sort -u >"$work/text"
    sort -u "$2" | comm -23 - "$work/text" |
      while IFS= read -r f; do
        if [ -s "$f" ]; then printf '%s:0: binary\n' "$f"; fi
      done >>"$work/hits"
  else
    tr '\n' '\0' <"$2" | xargs -0 grep -Il '' >"$3"
  fi
  i=0
  while IFS= read -r f; do
    i=$((i + 1))
    tr '\000' ' ' <"$f" | sed -E 's#\\+"#"#g; s#\\(\\|/|[bfnrt]|u[0-9A-Fa-f]{4})# #g' >"$3.d/$i"
  done <"$3"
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
# Nothing that matched is kept in a variable, so `sh -x` can't show it either.
scan() {
  [ -s "$3" ] || return 0
  if [ -n "${7:-}" ]; then
    paths "$2" "$3" | xargs -0 cat | $7 | grep . >/dev/null || return 0
  fi
  paths "$2" "$3" |
    xargs -0 grep -aHnoE $4 -e "$5" |
    ${6:-cat} |
    cut -d: -f1-2 |
    while IFS= read -r hit; do
      file=${hit%:*}
      [ "$2" = raw ] || file=$(sed -n "${file##*/}p" "$3")
      printf '%s:%s: %s\n' "$file" "${hit##*:}" "$1"
    done >>"$work/hits"
}

# job SCAN-ARGS...: run a scan in the background. Its errors go to
# $work/errors and it leaves a done marker, so after `wait` a failed or killed
# scan is caught (xargs' exit status can't tell an error from no match).
njobs=0
job() {
  njobs=$((njobs + 1))
  marker="$work/done.$njobs"
  printf '%s\n' "$marker" >>"$work/expected"
  { scan "$@" 2>>"$work/errors" && : >"$marker"; } &
}

token_filter() {
  grep -E '[A-Z][^:]*$' | grep -E '[a-z][^:]*$' | grep -E '[0-9][^:]*$' |
    grep -vE ':(toolu_|srvtoolu_|msg_|req_|call_)[^:]*$'
}

base64_filter() {
  grep -E '[A-Z][^:]*$' | grep -E '[a-z][^:]*$' | grep -E '[0-9][^:]*$' | grep -E '[+/][^:]*$'
}

email_filter() { grep -viE ':noreply@anthropic\.com$|@example\.(com|org|net)$'; }

# Screens: each pattern can't span the characters its screen splits on.
token_screen() {
  tr -cs 'A-Za-z0-9_-' '\n' | awk 'length >= 32' | grep '[A-Z]' | grep '[a-z]' | grep '[0-9]' |
    grep -vE '^(toolu_|srvtoolu_|msg_|req_|call_)'
}

base64_screen() {
  tr -cs 'A-Za-z0-9+/_-' '\n' | awk 'length >= 40' | grep '[A-Z]' | grep '[a-z]' | grep '[0-9]' |
    grep '[+/]'
}

email_screen() {
  tr -cs 'A-Za-z0-9._%+@-' '\n' | grep -F @ |
    grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' |
    grep -viE '^noreply@anthropic\.com$|@example\.(com|org|net)$'
}

url_screen() { tr -s '[:space:]"' '\n' | grep -E '://[^/:@]+:[^/@]+@'; }

env_screen() {
  grep -E "(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=$Q?$V"
}

param_screen() { grep -iE "(api_?key|token|secret|password)=$Q?$V"; }

header_screen() {
  grep -iE "(api[_-]?key|token|secret|password|authorization)\**[[:space:]]*:[[:space:]]*(\*+[[:space:]]*)?$Q?$V"
}

name_screen() { grep -iF "$name_words"; }
user_screen() { grep -F -e "$user"; }
host_screen() { grep -iF -e "$host"; }
github_screen() { grep -F -e "$github_id"; }

identity_rules() {
  [ -z "$github_id" ] ||
    job github-id dec "$1" '' "(^|$W)$github_id($W|\$)" cat github_screen
  [ -z "$user" ] || job home-path dec "$1" '' \
    "/(Users|home)/$user_re($W|\$)|-Users-$user_re-|%2[Ff](Users|home)%2[Ff]$user_re($W|\$)"
  [ -z "$host" ] || job hostname dec "$1" -i "(^|$W)$host_re($W|\$)" cat host_screen
  [ -z "$name_re" ] || job owner-name dec "$1" -i "$name_re" cat name_screen
  [ -z "$bare_user" ] || job username dec "$1" '' "(^|$W)$user_re($W|\$)" cat user_screen
  job account-id dec "$1" -i '(account|organization)_?(uuid|id)"[[:space:]]*:[[:space:]]*"[^]["]'
}

full_rules() {
  job anthropic-key dec "$1" '' 'sk-ant-[A-Za-z0-9_-]{10,}'
  job url-credentials dec "$1" '' \
    '[a-z][a-z0-9+.-]*://[^/[:space:]:@"]+:[^/[:space:]@"]+@' cat url_screen
  job secret-assignment dec "$1" '' \
    "(^|$W)[A-Z0-9_]*(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=$Q?$V" \
    cat env_screen
  job secret-assignment dec "$1" -i \
    "(^|$W)[A-Za-z0-9_]*(api_?key|token|secret|password)=$Q?$V" cat param_screen
  job secret-header dec "$1" -i \
    "(^|[^A-Za-z0-9_-])[A-Za-z0-9_-]*(api[_-]?key|token|secret|password|authorization)\**[[:space:]]*:[[:space:]]*(\*+[[:space:]]*)?$Q?$V" \
    cat header_screen
  job secret-json-field dec "$1" -i '(password|secret|token|api[_-]?key)"[[:space:]]*:[[:space:]]*"[^]["]'
  job webhook-path dec "$1" '' '/api/deploy/[A-Za-z0-9_-]{8,}'
  job base64 dec "$1" '' '[A-Za-z0-9+/_-]{40,}' base64_filter base64_screen
  job token dec "$1" '' '[A-Za-z0-9_-]{32,}' token_filter token_screen
  job email dec "$1" '' '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' email_filter email_screen
  identity_rules "$1"
  job image raw "$1" '' '"type"[[:space:]]*:[[:space:]]*"image"|data:image/|iVBORw0KGgo|/9j/4AAQ'
  job signature raw "$1" '' '"signature"[[:space:]]*:'
}

# The tracked files get the identity rules, plus the owner's own address.
tracked_rules() {
  identity_rules "$1"
  [ -z "$email" ] || job email dec "$1" -i "$(ere "$email")"
}

# The tracked files that exist, agent-logs/ left to the full rules.
tracked_files() {
  git ls-files -z | tr '\0' '\n' | grep -v '^agent-logs/' |
    while IFS= read -r f; do
      if [ -f "$f" ]; then printf '%s\n' "$f"; fi
    done
}

{
  : >"$work/full.raw"
  : >"$work/tracked.raw"
  if [ "${1:-}" = --tracked ]; then
    if ! root=$(git rev-parse --show-toplevel 2>/dev/null) || ! cd "$root"; then
      echo "check_logs_clean: --tracked needs a git work tree" >&3
      exit 2
    fi
    tracked_files >"$work/tracked.raw"
  elif [ $# -eq 0 ]; then
    if root=$(git rev-parse --show-toplevel 2>/dev/null); then
      cd "$root" || exit 2
      tracked_files >"$work/tracked.raw"
    fi
    if [ -d agent-logs ]; then find agent-logs -type f >"$work/full.raw"; fi
  else
    for path in "$@"; do
      if [ -d "$path" ]; then
        find "$path" -type f
      elif [ -f "$path" ]; then
        printf '%s\n' "$path"
      else
        echo "check_logs_clean: no such file or directory: $path" >&3
        exit 2
      fi
    done >"$work/full.raw"
  fi

  prepare full "$work/full.raw" "$work/full"
  prepare tracked "$work/tracked.raw" "$work/tracked"
} 3>&2 2>>"$work/errors"

full_rules "$work/full"
tracked_rules "$work/tracked"
wait

failed=
while IFS= read -r marker; do
  [ -e "$marker" ] || failed=1
done <"$work/expected"
# The errors themselves stay unprinted: they can quote patterns built from
# the owner's name and email.
if [ -n "$failed" ] || [ -s "$work/errors" ]; then
  echo "check_logs_clean: a scan failed" >&2
  exit 2
fi

if [ -s "$work/hits" ]; then
  sort -t: -k1,1 -k2,2n -k3 -u "$work/hits"
  exit 1
fi
exit 0
