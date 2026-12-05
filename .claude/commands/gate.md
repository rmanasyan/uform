---
description: Run a milestone gate (checks, review, QA, work-log sync, push) and summarize for the human
argument-hint: <milestone, e.g. M1>
---

Run the gate for milestone $ARGUMENTS, as defined in `docs/PRD.md`:

1. `mix precommit` must be green. Fix anything that isn't.
2. Dispatch the `elixir-reviewer` subagent on the milestone's diff. Fix the blocking and should-fix findings, re-running the checks after each fix.
3. If the milestone touches the UI, dispatch `qa-verifier` with the milestone's acceptance criteria, and `ui-reviewer` on the routes the milestone changed, in parallel. Fix the blocking and should-fix UI findings, and attach both agents' screenshots.
4. Run `scripts/decisions.sh --write`. If the work log changed, commit it as "Sync worklog commit refs".
5. Push to `main` (pre-approved), and confirm that CI is green with `gh run watch`.
6. Post the gate summary for the human:
   - what is done, against the acceptance criteria;
   - screenshots;
   - commands to try (for example `mix uform.plan --persona alex`);
   - known issues;
   - what's next.

Gates don't block: after the summary, continue with the next milestone unless the human has flagged something. Anything flagged becomes the next task.
