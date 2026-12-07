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
# unreadable file, a grep error or a pipeline stage killed by a signal is
# never read as clean, and with every rule each file is scanned, a file with a
# NUL byte being a hit of its own (`path:0: binary`). Under `sh -x` the
# scans' trace lands in the errors file too, so a traced run exits 2 rather
# than show what matched.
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
#   home      $LEAK_CHECK_HOME, else $HOME when it's under /Users/ (the Mac
#             the logs were written on). CI's /home/runner isn't the owner's
#             home and the logs mention it legitimately, so it's skipped.
#   user      the home's basename; as a bare word it's checked only for a
#             home under /Users/, because a user like `runner` can be an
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
# The names whose values are secrets in fields, and the first character of a
# quoted field value that isn't a placeholder, an empty value or a marker.
S='password|secret|token|api[_-]?key|authorization'
F="[^][\"'\$<{]"

# An ERE that matches the text literally.
ere() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'; }
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# Literal strings no pattern can know (private video titles a tool listed),
# one a line in $LEAK_CHECK_REDACTIONS, else agent-logs/raw/redactions.txt
# (gitignored); blank lines and # comments are skipped. The same list the
# export redacts with --redact-file.
redactions=${LEAK_CHECK_REDACTIONS:-agent-logs/raw/redactions.txt}
private_re=
if [ -f "$redactions" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in '' | '#'*) continue ;; esac
    private_re=${private_re:+$private_re|}$(ere "$line")
  done <"$redactions"
fi

git_value() { git config "$1" 2>/dev/null || git log -1 --format="$2" 2>/dev/null; }

name=${LEAK_CHECK_NAME:-$(git_value user.name %an)}
email=$(lower "${LEAK_CHECK_EMAIL:-$(git_value user.email %ae)}")
host=${LEAK_CHECK_HOSTNAME:-$(scutil --get LocalHostName 2>/dev/null || hostname 2>/dev/null)}
case $(lower "$host") in localhost | localhost.*) host= ;; esac
[ ${#host} -ge 4 ] || host=
host_re=$(ere "$host")

home=${LEAK_CHECK_HOME:-}
if [ -z "$home" ]; then
  case ${HOME:-} in /Users/*) home=$HOME ;; esac
fi
user=${home%/}
user=${user##*/}
case $user in '' | . | .. | *[!A-Za-z0-9._-]*) user= ;; esac
user_re=$(ere "$user")
case $home in /Users/*) bare_user=$user ;; *) bare_user= ;; esac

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

# Each pipeline stage reports its own failure (an error, or a kill by a
# signal) on stderr, which the scans send to the errors file: a pipeline's
# status is only its last command's, so under bash (macOS /bin/sh) a dead
# middle stage would otherwise read as "no match".
must() { "$@" || echo "check_logs_clean: $1 failed" >&2; }
# grep's 1 means no match.
grep_ok() {
  grep "$@"
  [ $? -le 1 ] || echo "check_logs_clean: grep failed" >&2
}
# xargs' 123 means a command exited 1-125: for grep, no match (its real
# errors print on their own).
xargs_ok() {
  xargs "$@"
  [ $? -le 123 ] || echo "check_logs_clean: xargs failed" >&2
}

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
    must tr '\n' '\0' <"$2" | xargs_ok -0 grep -Il '' | must sort -u >"$work/text"
    must sort -u "$2" | must comm -23 - "$work/text" |
      while IFS= read -r f; do
        if [ -s "$f" ]; then printf '%s:0: binary\n' "$f"; fi
      done >>"$work/hits"
  else
    must tr '\n' '\0' <"$2" | xargs_ok -0 grep -Il '' >"$3"
  fi
  i=0
  while IFS= read -r f; do
    i=$((i + 1))
    must tr '\000' ' ' <"$f" |
      must sed -E 's#\\+"#"#g; s#\\(\\|/|[bfnrt]|u[0-9A-Fa-f]{4})# #g' >"$3.d/$i"
  done <"$3"
}

# paths VIEW LIST: NUL-separated, the listed files (raw) or their decoded
# copies (dec).
paths() {
  i=0
  while IFS= read -r f; do
    i=$((i + 1))
    if [ "$1" = raw ]; then printf '%s\n' "$f"; else printf '%s\n' "$2.d/$i"; fi
  done <"$2" | must tr '\n' '\0'
}

# scan NAME VIEW LIST FLAGS ERE [FILTER [SCREEN]]: record `path:line: NAME`
# for each line of the listed files where the ERE matches and FILTER (reading
# `path:line:match` lines) keeps a match. VIEW is dec or raw. BSD grep is slow
# on long lines for patterns that don't start with a literal, so those get a
# SCREEN: a cheaper pass over all the files at once that finds every hit the
# ERE would (and maybe more). Only when it finds something does the ERE run.
# Nothing that matched is kept in a variable, so a trace can't show it.
scan() {
  [ -s "$3" ] || return 0
  if [ -n "${7:-}" ]; then
    paths "$2" "$3" | xargs_ok -0 cat | $7 | grep . >/dev/null
    case $? in
    0) ;;
    1) return 0 ;;
    *) echo "check_logs_clean: grep failed" >&2 ;;
    esac
  fi
  paths "$2" "$3" |
    xargs_ok -0 grep -aHnoE $4 -e "$5" |
    ${6:-no_filter} |
    must cut -d: -f1-2 |
    while IFS= read -r hit; do
      file=${hit%:*}
      if [ "$2" = dec ]; then
        file=$(sed -n "${file##*/}p" "$3") || echo "check_logs_clean: sed failed" >&2
      fi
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

no_filter() { must cat; }

token_filter() {
  grep_ok -E '[A-Z][^:]*$' | grep_ok -E '[a-z][^:]*$' | grep_ok -E '[0-9][^:]*$' |
    grep_ok -vE ':(toolu_|srvtoolu_|msg_|req_|call_)[^:]*$'
}

# A run (the last `:` field) counts as base64 when `+` or `/` split it and one
# segment is 16+ characters mixing upper case, lower case and a digit.
base64_segments='{
  n = split($NF, segment, /[+\/]/)
  if (n < 2) next
  for (i = 1; i <= n; i++)
    if (length(segment[i]) >= 16 && segment[i] ~ /[A-Z]/ && segment[i] ~ /[a-z]/ &&
        segment[i] ~ /[0-9]/) { print; next }
}'

base64_filter() { must awk -F: "$base64_segments"; }

email_filter() { grep_ok -viE ':noreply@anthropic\.com$|@example\.(com|org|net)$'; }

# Screens: each pattern can't span the characters its screen splits on.
token_screen() {
  must tr -cs 'A-Za-z0-9_-' '\n' | must awk 'length >= 32' |
    grep_ok '[A-Z]' | grep_ok '[a-z]' | grep_ok '[0-9]' |
    grep_ok -vE '^(toolu_|srvtoolu_|msg_|req_|call_)'
}

base64_screen() {
  must tr -cs 'A-Za-z0-9+/_-' '\n' | must awk 'length >= 40' | must awk -F: "$base64_segments"
}

email_screen() {
  must tr -cs 'A-Za-z0-9._%+@-' '\n' | grep_ok -F @ |
    grep_ok -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' |
    grep_ok -viE '^noreply@anthropic\.com$|@example\.(com|org|net)$'
}

url_screen() { must tr -s '[:space:]"' '\n' | grep_ok -E '://[^/:@]+:[^/@]+@'; }

env_screen() {
  grep_ok -E "(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=$Q?$V"
}

param_screen() { grep_ok -iE "(api[_-]?key|token|secret|password)=$Q?$V"; }

header_screen() {
  grep_ok -iE "(api[_-]?key|token|secret|password|authorization)\**[[:space:]]*:[[:space:]]*(\*+[[:space:]]*)?$Q?$V"
}

name_screen() { grep_ok -iF "$name_words"; }
user_screen() { grep_ok -F -e "$user"; }
host_screen() { grep_ok -iF -e "$host"; }
github_screen() { grep_ok -F -e "$github_id"; }

identity_rules() {
  [ -z "$private_re" ] || job private dec "$1" '' "$private_re"
  [ -z "$github_id" ] ||
    job github-id dec "$1" '' "(^|$W)$github_id($W|\$)" no_filter github_screen
  [ -z "$user" ] ||
    job home-path dec "$1" '' "/(Users|home)/$user_re($W|\$)|-Users-$user_re-"
  [ -z "$user" ] || job home-path dec "$1" -i "%2F(Users|home)%2F$user_re($W|\$)"
  [ -z "$host" ] || job hostname dec "$1" -i "(^|$W)$host_re($W|\$)" no_filter host_screen
  [ -z "$name_re" ] || job owner-name dec "$1" -i "$name_re" no_filter name_screen
  [ -z "$bare_user" ] ||
    job username dec "$1" '' "(^|$W)$user_re($W|\$)" no_filter user_screen
  job account-id dec "$1" -i '(account|organization)_?(uuid|id)"[[:space:]]*:[[:space:]]*"[^]["]'
}

full_rules() {
  job anthropic-key dec "$1" '' 'sk-ant-[A-Za-z0-9_-]{10,}'
  job elevenlabs-key dec "$1" '' 'sk_[0-9a-f]{40,}'
  job youtube-channel dec "$1" '' '(^|[^A-Za-z0-9_-])UC[A-Za-z0-9_-]{22}($|[^A-Za-z0-9_-])'
  job url-credentials dec "$1" '' \
    '[a-z][a-z0-9+.-]*://[^/[:space:]:@"]+:[^/[:space:]@"]+@' no_filter url_screen
  job secret-assignment dec "$1" '' \
    "(^|$W)[A-Z0-9_]*(KEY|SECRET|TOKEN|PASSWORD|PASS|DATABASE_URL|ACCESS_CODE)[A-Z0-9_]*=$Q?$V" \
    no_filter env_screen
  job secret-assignment dec "$1" -i \
    "(^|[^A-Za-z0-9_-])[A-Za-z0-9_-]*(api[_-]?key|token|secret|password)=$Q?$V" \
    no_filter param_screen
  job secret-header dec "$1" -i \
    "(^|[^A-Za-z0-9_-])[A-Za-z0-9_-]*(api[_-]?key|token|secret|password|authorization)\**[[:space:]]*:[[:space:]]*(\*+[[:space:]]*)?$Q?$V" \
    no_filter header_screen
  job secret-json-field dec "$1" -i "($S)$Q?[[:space:]]*(:|=>)[[:space:]]*$Q$F"
  job secret-json-field dec "$1" -i "\{[[:space:]]*$Q[A-Za-z0-9_-]*($S)$Q[[:space:]]*,[[:space:]]*$Q$F"
  job webhook-path dec "$1" '' '/api/deploy/[A-Za-z0-9_-]{8,}'
  job base64 dec "$1" '' '[A-Za-z0-9+/_-]{40,}' base64_filter base64_screen
  job token dec "$1" '' '[A-Za-z0-9_-]{32,}' token_filter token_screen
  job email dec "$1" '' '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' email_filter email_screen
  identity_rules "$1"
  job image raw "$1" '' \
    '"type"[[:space:]]*:[[:space:]]*"(image|document)"|data:image/|iVBORw0KGgo|/9j/4AAQ'
  job signature raw "$1" '' '"signature"[[:space:]]*:'
}

# The tracked files get the identity rules, plus the owner's own address.
tracked_rules() {
  identity_rules "$1"
  [ -z "$email" ] || job email dec "$1" -i "$(ere "$email")"
}

# The tracked files that exist, agent-logs/ left to the full rules.
tracked_files() {
  must git ls-files -z | must tr '\0' '\n' | grep_ok -v '^agent-logs/' |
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
    # agent-logs/raw/ is the gitignored raw side (and the redaction list): never committed.
    if [ -d agent-logs ]; then must find agent-logs -path agent-logs/raw -prune -o -type f -print >"$work/full.raw"; fi
  else
    for path in "$@"; do
      if [ -d "$path" ]; then
        must find "$path" -path '*agent-logs/raw' -prune -o -type f -print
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
  sort -t: -k1,1 -k2,2n -k3 -u "$work/hits" || exit 2
  exit 1
fi
exit 0
