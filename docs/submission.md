# Submission form fields

Paste these into the Proxify Hackathons form. Counts are in the HTML comments (view the raw file).

## Project name

uform

## Short summary (200 characters max)

uform turns your skills and a goal into a personal learning path. It skips what you already know from another stack and plans short sessions around your real week.
<!-- 163 chars -->

## Full description (about 280 words)

I built uform, a Phoenix LiveView app that takes a developer's skills and a goal (a role, a project or a new stack) and returns a personal learning path. Two ideas shape it. The first is "skip what you know": a step you already cover from another stack is shortened or skipped, and every saving comes with a reason. The second is "fits your real life": the path is planned in short sessions around your hours, days, pace and deadline, and when you miss a day it reschedules from today.

The five core capabilities are all in the demo: a skill profile, a gap analysis, a learning path with estimates and a finish date, a progress check that moves the date and makes a new path version with a diff, and an agent feature. The coach reads a free-text goal, writes transfer notes and a micro-task for each step, explains a replan, and quizzes you to tell when a step is done.

Every LLM call is asynchronous, capped by max_tokens, and checked against the skill catalog. When a call fails or is switched off, a deterministic stand-in appears with a badge saying so. A circuit breaker, a token budget and a fault-injection panel cover the failures. Extensions: a skill graph, calendar and Markdown export, AI-drafted skill maps for any field, and a deployed demo with rate limits.

The planning core is pure Elixir, tested with StreamData properties. I built it with Claude Code and subagents, from a PRD and per-milestone plans with review gates. I made the product calls. Every decision is logged and linked to its commits, git hooks enforce it, and the agent logs are sanitized and leak-checked.
<!-- 280 words -->

## Short variant of the description (600 characters max)

I built uform, a Phoenix LiveView app that turns a developer's skills and a goal into a personal learning path. It skips or shortens steps you already know from another stack and explains each saving. It plans short sessions around your real week and reschedules when you miss a day. A Claude coach writes transfer notes, micro-tasks and quizzes; every call is validated against the skill catalog and falls back to a visible, deterministic stand-in if it fails. Built with Claude Code and subagents, from a PRD with review gates; I made the product calls.
<!-- 555 chars -->

## Stack

Elixir

## Links

- **Repo:** https://github.com/rmanasyan/uform
- **Live demo:** https://uform.mnsn.pro (click "Try the demo", no sign-up)
- **Video:** https://youtu.be/9gJYbIE5pyU (unlisted, 2:50; recorded by a Playwright script an agent wrote, edited in Remotion, voiceover in my cloned voice)

## Pre-submit checklist

After recording (see `docs/demo/run-sheet.md`, "After recording"):

- [x] Video uploaded; the link is in `README.md` (the "Video" line) and above in this file.
- [ ] `/export-logs` re-run, so the logs include the latest sessions, and `scripts/check_logs_clean.sh` is clean. Commit the refreshed `agent-logs/` with a `Decision: D2` trailer, then run `scripts/decisions.sh --write` and commit it as "Sync worklog commit refs".
- [ ] `scripts/decisions.sh` shows no NONE.
- [ ] The work log (`.worklog/README.md`) is under 200 lines.
- [ ] The "Looking back" lines are edited by you.
- [ ] CI is green on `main`.
- [ ] The deploy is up: https://uform.mnsn.pro opens and "Try the demo" works.
- [ ] You press Submit.
