# uform: agent guide

@AGENTS.md

## What this is

uform is a Phoenix 1.8 LiveView app (Elixir 1.20 / OTP 29, Ecto + PostgreSQL) built for the Proxify hackathon challenge "Go beyond your stack". It turns a developer's skills and a goal into a personal, transfer-aware learning path planned in short sessions.

- The roadmap is `docs/PRD.md`. Read the section for the milestone you're working on before you write code.
- Per-milestone task plans live in `docs/plans/`.
- `docs/PRD.md` holds the acceptance criteria for the five core capabilities (C1–C5). Every feature traces back to one of them, or to an extension listed there.

## Environment

- Elixir and OTP live in `~/.elixir-install` and aren't on the default PATH. Prefix shell commands with:
  `export PATH=$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH`
- PostgreSQL runs on a dedicated Postgres.app server, "uform", on `localhost:5434` (user `postgres`). Never use the 5432 server, which holds other projects. `PGPORT` overrides the port.
- While `mix phx.server` is running, Tidewave MCP is available at `http://localhost:4000/tidewave/mcp`. Use it to evaluate code in the running app, run SQL, and read docs and logs, instead of guessing.

## Rules

- **Decisions:**
  - Log `Dn` in `.worklog/README.md` (use `/decision`) no later than the first commit that carries it out.
  - Every commit that carries a decision out ends with `Decision: Dn` trailer lines as the **last** lines, after `Co-Authored-By`.
  - `.githooks/commit-msg` enforces this; `scripts/decisions.sh` shows which commits carry each decision.
- **Work log:**
  - Under 200 lines, one line per field, no names or personal details.
  - Record the agent's role honestly.
  - Days: day 1 = Fri 4 Dec 2026, …, day 5 = Tue 8 Dec.
- **History:** never squash, rebase, amend a pushed commit, or force-push.
- **Secrets:**
  - Never read, print or commit `.env*` files.
  - Keys come only from env vars, loaded by the app.
  - Never export `ANTHROPIC_API_KEY` in the shell that runs Claude Code.
- **Architecture:**
  - `lib/uform/planning/` is a pure core: no Repo, no IO, plain structs in and out.
  - Contexts own the Repo and take `%Scope{}` as their first argument.
  - LiveViews stay thin.
  - LLM calls go only through the `Uform.LLM` behaviour: run asynchronously, with an explicit `max_tokens`, output validated against the catalog, and a visible fallback.
- **UI:** no daisyUI. Use our own Tailwind v4 design tokens and HEEx components (PRD, UI/UX section). Use components from `core_components.ex` and `uform_components.ex`.
- **Tests:**
  - TDD for core logic, with StreamData properties for the planner invariants.
  - Mox for `Uform.LLM`, and `Req.Test` for HTTP.
  - No live LLM calls in the default test run (use `@tag :live_llm`).
- **Done means** `mix precommit` is green.

## Workflow

PRD → superpowers:writing-plans for each milestone → superpowers:subagent-driven-development → `elixir-reviewer` → `/gate Mx` → next milestone.

- Run `/ui-review` (the `ui-reviewer` agent) after any task that adds or reshapes a screen, or that changes shared components or tokens, and at every UI gate. Skip it for copy-only and test-only changes.
- Gates are non-blocking human reviews: post the summary, then carry on.
- Pre-approved: commits and pushes to `main` on the public repo.
- Ask first: deploy changes and the final submission.
