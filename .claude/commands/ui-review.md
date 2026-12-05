---
description: Review the UI with the ui-reviewer agent, fix what it finds, and review once more
argument-hint: <routes, e.g. /today /path, or "changed">
---

Review the uform UI for: $ARGUMENTS (if that is empty, review "changed").

1. Make sure `mix phx.server` is running on http://localhost:4000.
2. Dispatch the `ui-reviewer` subagent with the routes above (for "changed", give it the base: the last gate's commit or `origin/main`).
3. Fix every blocking and should-fix finding in the components or LiveViews that own the markup, using the tokens and components in `docs/design.md`. Keep every `id` and test hook. Run `mix precommit` after the fixes.
4. Dispatch `ui-reviewer` once more on the same routes to confirm.
5. Report: the verdict, what was fixed (with commits), and every finding left open with the reason.
