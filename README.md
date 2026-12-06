# uform

**You + form.** uform takes your current skills and a goal (a role, a project or a new stack) and gives you a personal learning path. Steps you already cover from another stack are shortened or skipped, and every saving is explained. The path is planned in short sessions that fit your real week, and when you miss a day it reschedules without the guilt.

Built for the Proxify hackathon challenge *Go beyond your stack*.

| | |
|---|---|
| **Stack** | **Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto + PostgreSQL** |
| Interface | Web UI (LiveView) |
| LLM | Claude Opus 5.5 via the Anthropic Messages API (raw HTTP with `Req`) |
| Roadmap | [`docs/PRD.md`](docs/PRD.md) |
| Decision log | [`.worklog/README.md`](.worklog/README.md) |

> Status: work in progress. The five core capabilities land milestone by milestone (see the PRD).

## Run it locally

Prerequisites:

- Elixir 1.20 / Erlang OTP 29, as pinned in `.tool-versions`. Install them with asdf or mise, or with the official installer: `curl -fsSO https://elixir-lang.org/install.sh && sh install.sh elixir@1.20.5 otp@29.1.3`.
- PostgreSQL 14 or newer on `localhost:5434`, with user `postgres` and password `postgres`. Postgres.app or Docker both work. To use another port, set `PGPORT`, for example `PGPORT=5432 mix setup`.

```bash
git clone <this repo> uform && cd uform
mix setup            # git hooks, deps, database, migrations, seeds, assets
mix phx.server       # then open http://localhost:4000
```

To enable the AI features, create a `.env` file in the project root (it's gitignored):

```bash
ANTHROPIC_API_KEY=your-key-here
```

Without a key, uform still works: every AI feature falls back to deterministic output and tells you so.

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `ANTHROPIC_API_KEY` | none | Enables the LLM features |
| `UFORM_LLM_MODEL` | `claude-opus-5-5` | Model used for the agent features |
| `UFORM_LLM_DAILY_TOKENS` | `200000` | Daily token cap across all LLM calls |
| `UFORM_CHAOS` | `0` | Set to `1` to show the LLM fault-injection panel |
| `UFORM_PROXY_HOPS` | `1` | Proxies in front of the app in production; set to `2` behind a CDN |
| `PHX_HOST` | none, required in production | Public host name, such as `uform.mnsn.pro` |
| `SECRET_KEY_BASE` | none, required in production | Signs and encrypts cookies (`mix phx.gen.secret`) |
| `DATABASE_URL` | none, required in production | `ecto://USER:PASS@HOST/DATABASE` |
| `POOL_SIZE` | `10` | Database connections in production |
| `SMTP_USERNAME` | none, required in production | iCloud Mail address that sends login links |
| `SMTP_PASSWORD` | none, required in production | App-specific password for that account |
| `MAIL_FROM` | none, required in production | Sender address of account emails |

In development, mail goes to `/dev/mailbox` and none of the production variables are needed. The production setup (Dokploy, DNS, the SMTP check and rolling back) is in [`docs/DEPLOY.md`](docs/DEPLOY.md).

## Quality checks

```bash
mix precommit        # compile (warnings as errors), format, credo --strict, sobelow, tests
```

## How this was built

uform was built with Claude Code, following a PRD and per-milestone plans. Agent configuration lives in `CLAUDE.md`, `AGENTS.md`, `.claude/` and `.githooks/`, and the sanitized session logs are in `agent-logs/`. Every decision in the work log links to its commits through `Decision: Dn` trailers.
