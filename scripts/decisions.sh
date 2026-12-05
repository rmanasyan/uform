#!/bin/sh
# Lists the commits tagged "Decision: Dn" for every decision in the work log.
#   scripts/decisions.sh           print "Dn: <hashes>" (or NONE) per decision
#   scripts/decisions.sh --write   also fill each decision's "Commits:" line
set -eu
cd "$(git rev-parse --show-toplevel)"
worklog=".worklog/README.md"
write=false
[ "${1:-}" = "--write" ] && write=true

ids=$(grep -oE '^### D[0-9]+\. ' "$worklog" | sed -E 's/^### (D[0-9]+)\. /\1/')
missing=0

for id in $ids; do
  hashes=$(git log --reverse --format=%h --grep="^Decision: $id\$" | tr '\n' ' ' | sed 's/ $//')
  if [ -z "$hashes" ]; then
    echo "$id: NONE"
    missing=$((missing + 1))
    continue
  fi
  echo "$id: $hashes"

  if $write; then
    formatted=$(printf '%s' "$hashes" | sed -E 's/([0-9a-f]+)/`\1`/g; s/ /, /g')
    awk -v id="$id" -v val="$formatted" '
      /^### D[0-9]+\. / { cur = (index($0, "### " id ". ") == 1) }
      cur && /^- \*\*Commits:\*\*/ { $0 = "- **Commits:** " val }
      { print }' "$worklog" > "$worklog.tmp"
    mv "$worklog.tmp" "$worklog"
  fi
done

[ "$missing" -eq 0 ] || echo "$missing decision(s) have no tagged commits yet." >&2
