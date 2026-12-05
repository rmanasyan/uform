#!/bin/sh
# Stop: if Elixir code changed, make sure it still compiles without warnings.
# Exit code 2 hands the compiler output back to the agent to fix before stopping.
[ "$(jq -r '.stop_hook_active // false')" = "true" ] && exit 0

cd "$CLAUDE_PROJECT_DIR" || exit 0
[ -n "$(git status --porcelain -- lib test config 2>/dev/null)" ] || exit 0

. "$CLAUDE_PROJECT_DIR/.claude/hooks/elixir_path.sh"
command -v mix >/dev/null 2>&1 || exit 0

if ! out=$(mix compile --warnings-as-errors 2>&1); then
  printf 'mix compile --warnings-as-errors failed; fix before finishing:\n%s\n' "$out" | tail -40 >&2
  exit 2
fi
exit 0
