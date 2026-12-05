# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files.

## Linking decisions to your git history

1. Each decision has an ID (`D1`, `D2`, …) in the order it was made.
2. It is logged here in the same commit as the first code that carries it out, or earlier.
3. Every commit that carries it out ends with a `Decision: Dn` trailer (one line per decision). The `.githooks/commit-msg` hook enforces this, and `scripts/decisions.sh` lists the commits for each decision.

```
git log --grep="Decision: D4" --oneline
git log --oneline -- .worklog/README.md
```

## About your build

| | |
|---|---|
| Stack you built in | Elixir 1.20 / OTP 29, Phoenix 1.8 (LiveView), PostgreSQL |
| Interface (API, CLI, UI, other) | Web UI (Phoenix LiveView) |
| Coding agent(s) and model(s) | Claude Code (desktop app) with Claude Opus 5.5, plus the public superpowers skills plugin |
| LLM used in the agent feature | Claude Opus 5.5 (`claude-opus-5-5`) through the Messages API |
| Extensions built, if any | Filled in at the end |

## Decisions

### D1. Build in Elixir with Phoenix LiveView, not Rust

- **When:** day 2
- **Area:** stack
- **Context:** distance "far" allows Rust or Elixir. My home stack is TypeScript on the frontend. Judges score idiomatic code, LLM-failure handling and a 3-minute UI demo.
- **Options considered:** Rust with Axum, Askama and HTMX; Elixir with Phoenix LiveView.
- **Choice:** Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto with PostgreSQL.
- **Why:** LiveView gives a rich real-time UI without a JS app, and OTP supervision, timeouts and `start_async` are the idiomatic answer to failing LLM calls. Trade-off: dynamic typing, in a paradigm I still read slowly.
- **Agent's role:** the agent compared both stacks against the scoring rules and recommended Elixir. I made the call. It then installed the toolchain and ran `mix phx.new`.
- **Commits:** filled in by `scripts/decisions.sh`
- **Looking back:** filled in on day 5

## Anything else

Filled in at the end: known limitations, five-day shortcuts, and what I'd build next.
