#!/bin/sh
# PostToolUse: run `mix format` on an Elixir file right after an agent edits it.
file=$(jq -r '.tool_input.file_path // empty')
case "$file" in
  *.ex|*.exs|*.heex) ;;
  *) exit 0 ;;
esac
[ -f "$file" ] || exit 0

cd "$CLAUDE_PROJECT_DIR" || exit 0
. "$CLAUDE_PROJECT_DIR/.claude/hooks/elixir_path.sh"
mix format "$file" >/dev/null 2>&1 || true
exit 0
