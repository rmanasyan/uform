---
description: Log a new decision (next Dn) in the work log before the code that carries it out
argument-hint: <decision title>
---

Log a new decision titled "$ARGUMENTS" in `.worklog/README.md`:

1. Find the highest existing `### Dn.` heading, and use the next number.
2. Add the block before `## Anything else`, using the field list in `.claude/agents/worklog-scribe.md`. Fill every field from this conversation, one line each, with an honest **Agent's role**. Write "filled in by `scripts/decisions.sh`" for Commits and "filled in on day 5" for Looking back.
3. Check that `wc -l .worklog/README.md` is under 200.
4. Stage the work-log change together with the first code that carries the decision out. End that commit, and every later commit that carries it out, with `Decision: Dn` as the last line, after `Co-Authored-By`.
