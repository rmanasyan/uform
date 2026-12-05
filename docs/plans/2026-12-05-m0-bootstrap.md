# M0 Bootstrap Implementation Plan

> **For agentic workers:** M0 runs natively in the planning session, because it is setup-heavy and depends on decisions made in that conversation. One fresh `elixir-reviewer` pass happens at the end. From M1 on, use superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax.

**Goal:** a public `uform` repo with a booting Phoenix 1.8 app, the PRD, a worklog holding D1–D3, enforced decision trailers, the agent configuration and green CI.

**Architecture:** a standard `mix phx.new` (LiveView, Ecto/Postgres, binary ids). On top of it go repo-level guardrails: git hooks, Claude Code hooks, subagents, slash commands, Tidewave MCP and GitHub Actions.

**Tech Stack:** Elixir (latest) / OTP (latest) from the official installer, Phoenix 1.8, Postgres.app, Credo, Sobelow, StreamData, Mox, Dotenvy, Tidewave and GitHub Actions (erlef/setup-beam).

**Spec:** `docs/PRD.md`

## Global Constraints

- The first commit uses the repo-local identity: your real name plus `<id>+<login>@users.noreply.github.com`. Never the global gmail.
- Every commit that carries out a decision ends with a `Decision: Dn` trailer, placed **after** `Co-Authored-By`.
- `.worklog/README.md` stays under 200 lines, holds no personal details, and has the example removed.
- No secrets in the repo. `.env*` is gitignored and `Read(.env*)` is denied to agents.
- Never squash, rebase or force-push.

## Review Focus

- The commit-msg hook is given a message with a `Decision: D9` trailer while the staged worklog has no D9. It must reject the commit with a clear message.
- The commit-msg hook is given a message whose Decision trailer comes before `Co-Authored-By`. It must reject it, because the trailer has to be last.
- The pre-commit hook sees a staged file containing `sk-ant-`. It must reject the commit.
- The worklog grows to 200 lines. The pre-commit hook must reject the commit.
- CI runs on a fresh runner with no `.env`. The app must still compile and test, because dotenv loading tolerates a missing file.

---

### Task 1: Toolchain

- [ ] Run the official `install.sh elixir@latest otp@latest`. Add the two PATH lines it prints to `~/.zshrc` and `~/.zprofile`.
- [ ] Verify: `elixir --version` shows the installed versions, and `erl` runs.
- [ ] Run `mix local.hex --force && mix local.rebar --force && mix archive.install hex phx_new --force`.
- [ ] Verify: `mix phx.new --version` prints Phoenix v1.8.x.
- [ ] Postgres.app is running: `psql -h localhost -U postgres -c 'select 1'` succeeds.

### Task 2: Scaffold and identity (D1)

**Files:**
- Create: the whole `mix phx.new` tree.
- Add `priv/catalog/dev/skills.json` (the kit file, verbatim).
- Add `.worklog/README.md` (the template with the example deleted, the About table started, and D1).
- Add `.tool-versions`.

- [ ] Run `mix phx.new . --app uform --module Uform --binary-id --install` in `~/Code/uform`.
- [ ] Run `git init -b main`. Set the repo-local `user.name` and `user.email` from `gh api user` (`<id>+<login>@users.noreply.github.com`).
- [ ] Verify: `mix ecto.create && mix test` passes, and `mix phx.server` serves `/`.
- [ ] Copy in the kit files and write the D1 entry.
- [ ] Commit "Scaffold Phoenix 1.8 app for uform" with the trailer `Decision: D1`.

### Task 3: Docs

**Files:** create `docs/PRD.md` (the approved plan), `docs/plans/2026-12-05-m0-bootstrap.md` (this file) and `README.md` (stack = Elixir + Phoenix LiveView, prerequisites, a local run in about 5 commands, an env table, a link to the kit).

- [ ] Commit "Add PRD, M0 plan and README skeleton" with the trailer `Decision: D1`.

### Task 4: Decision-trailer guardrails (D2)

**Files:**
- Create `.githooks/commit-msg` and `.githooks/pre-commit`.
- Create `scripts/decisions.sh`.
- Test in `test/tooling/git_hooks_test.exs`.

**Interfaces:**
- `commit-msg <msgfile>` exits 0 or 1. It reads the staged worklog with `git show :.worklog/README.md`.
- `pre-commit` runs `mix format --check-formatted` on the staged Elixir files, a staged-content scan for `sk-ant-`, and a check that the worklog has fewer than 200 lines.
- `scripts/decisions.sh [--write]` prints `Dn: <hashes|NONE>` for every `### Dn.` heading. With `--write`, it fills each entry's `**Commits:**` line.

- [ ] Write ExUnit tests. Each one creates a temporary git repo in `System.tmp_dir!/0`, copies in the hooks and runs them with `System.cmd/3`:
  - `rejects trailer for unknown decision`: exit status 1, output mentions `D9`.
  - `rejects decision trailer not on last lines`: status 1.
  - `accepts known decision after co-authored-by`: status 0.
  - `pre-commit rejects staged anthropic key`: status 1.
  - `pre-commit rejects 200-line worklog`: status 1.
- [ ] Run `mix test test/tooling`. Expected: FAIL (the hooks don't exist yet).
- [ ] Implement the hooks in POSIX `sh`. Warn, without blocking, when code paths changed and there's no trailer.
- [ ] Run `mix test test/tooling`. Expected: PASS. Then `git config core.hooksPath .githooks`.
- [ ] Add D2 to the worklog. Commit "Enforce decision trailers with git hooks" with the trailer `Decision: D2`.

### Task 5: Agent configuration (D2)

**Files:**
- `CLAUDE.md`: imports `@AGENTS.md`; covers the decision rules, gates, secrets and commands.
- `.claude/settings.json`:
  - an allowlist for mix, git read-only commands and gh;
  - deny `Read(./.env*)`;
  - a PostToolUse hook that runs `.claude/hooks/format.sh`;
  - a Stop hook that runs `.claude/hooks/compile_check.sh`.
- `.claude/agents/`: `elixir-reviewer.md`, `qa-verifier.md`, `worklog-scribe.md`.
- `.claude/commands/`: `decision.md`, `gate.md`, `export-logs.md`.
- `.mcp.json`: Tidewave over HTTP at `http://localhost:4000/tidewave/mcp`.
- `.gitignore`: add `.env*`, `.claude/settings.local.json` and `/agent-logs/raw/`.

- [ ] Verify: `jq . .claude/settings.json .mcp.json` parses. Editing a `.ex` file triggers the format hook (check with a scratch edit).
- [ ] Commit "Add Claude Code agent configuration" with the trailer `Decision: D2`.

### Task 6: Quality tooling and CI (D3)

**Files:**
- `mix.exs`: add `credo`, `sobelow` (dev/test), `stream_data` and `mox` (test), `dotenvy`, and `tidewave` (dev). Extend the `precommit` alias to: compile with warnings as errors, `deps.unlock --unused`, `format`, `credo --strict`, `sobelow --config --exit`, `test`.
- `config/runtime.exs`: in dev and test, source `.env` through Dotenvy, tolerating a missing file.
- `lib/uform_web/endpoint.ex`: the Tidewave plug, under `code_reloading?`.
- `.credo.exs` and `.sobelow-conf`.
- `.github/workflows/ci.yml`: setup-beam with `version-file: .tool-versions`, a Postgres 17 service, cached deps and `_build`, and these checks: `format --check-formatted`, compile with warnings as errors, credo, sobelow, test.

- [ ] Verify: `mix precommit` is green locally.
- [ ] Add D3 to the worklog. Commit "Add quality tooling, Tidewave and CI" with the trailer `Decision: D3`.

### Task 7: Publish

- [ ] Run `gh repo create uform --public --source . --remote origin --push` (pre-approved).
- [ ] Verify: `gh run watch` shows CI green, and `scripts/decisions.sh` lists D1–D3 with their commits.
- [ ] Run `scripts/decisions.sh --write`. Commit "Sync worklog commit refs".
- [ ] Gate A summary for you: the repo URL, what to skim, and what's next (M1).
