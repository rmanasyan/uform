# uform

**You + form.** uform takes your current skills and a goal (a role, a project or a new stack) and gives you a personal learning path. Steps you already cover from another stack are shortened or skipped, and every saving is explained. The path is planned in short sessions that fit your real week, and when you miss a day it reschedules without the guilt.

Built for the Proxify hackathon challenge *Go beyond your stack*.

- **Live demo:** [uform.mnsn.pro](https://uform.mnsn.pro). Click "Try the demo": you start as the persona Alex, no sign-up.
- **Video:** [youtu.be/9gJYbIE5pyU](https://youtu.be/9gJYbIE5pyU) (2:50, all five capabilities, with chapters). Recorded by a Playwright script an agent wrote, edited in Remotion; the voiceover is my own voice, cloned with ElevenLabs. How it's made: [`video/`](video) and the [run-sheet](docs/demo/run-sheet.md#agent-made-cut).

| | |
|---|---|
| **Stack** | **Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto + PostgreSQL** |
| Interface | Web UI (LiveView) |
| LLM | Claude Opus 5.5 via the Anthropic Messages API (raw HTTP with `Req`) |
| Roadmap | [`docs/PRD.md`](docs/PRD.md) |
| Decision log | [`.worklog/README.md`](.worklog/README.md) |

## What it does

Five core capabilities, each covered by tests and shown in the demo:

| | Capability | In one line |
|---|---|---|
| C1 | Skill profile | Skills with a level and years of use, a goal (template or free text) and a real week: hours, session length, days, pace and deadline. |
| C2 | Gap analysis | The skills your goal needs, from current to target level, each with a reason. What you already know shows separately, with the transfer saving. Add or remove a skill and the list updates live. |
| C3 | Learning path | Steps in prerequisite order, each with an estimate and its discount, a finish date for the Sprint, Steady and Gentle paces, and a check against your budget. |
| C4 | Progress check | Mark a step done and the finish date moves. A missed day reschedules from today. A changed goal makes a new path version, with a diff of what was added, removed or moved. |
| C5 | Agent feature | The coach reads a free-text goal, writes transfer notes and a micro-task for each step, gives each session a card, explains a replan, and quizzes you to tell when a step is done. |

Extensions:

- **Skill graph:** the gaps drawn as a graph, server-side SVG.
- **Calendar and Markdown export:** the path as an `.ics` file or a checklist.
- **Any-domain skill maps:** the AI drafts a skill map for a field outside software, you review it, then make it your goal.
- **Deployed with rate limits** at uform.mnsn.pro.

![Today: one study session card with a topic, a task and a check](docs/screenshots/today.png)

Today shows one session at a time, with its AI badge.

![Gaps in graph view: skills and their prerequisites](docs/screenshots/gaps-graph.png)

Gaps as a graph, with the same skills and their prerequisites.

![Path with paces and budget](docs/screenshots/path.png)

Path with the three paces and whether the plan fits the budget.

![Progress with a version diff and the coach's summary](docs/screenshots/progress.png)

Progress after Alex drops Docker: version 2, its diff, and the coach's summary of what changed.

![A reviewed skill map draft](docs/screenshots/domain.png)

A skill map the AI drafted, ready to review.

## How the AI degrades

Every LLM call is asynchronous (`start_async`), bounded (20 s; 60 s for a skill-map draft) and capped by `max_tokens`. Answers are checked against the catalog, so the model can't name a skill that doesn't exist. When a call can't be used, uform doesn't hide the block or wait on a spinner. It shows a deterministic stand-in and says so.

- **Badges.** Every AI block carries one: **AI** for a fresh answer, **Saved answer** for the last good one, and a fallback label (for example **Standard notes**) with the reason in brackets.
- **Retries and a circuit.** Req retries 429, 529 and 5xx twice and honours `retry-after`. A `:fuse` circuit opens after 3 failures in 30 seconds and stays open for 30.
- **Budget and throttle.** A daily token budget (`UFORM_LLM_DAILY_TOKENS`) counts from the `llm_calls` table. A per-user throttle stops one learner spending everyone's tokens.
- **Fallbacks.** A keyword matcher for goals, standard transfer notes, a one-sentence replan diff and a self-check list in place of the quiz. The reasons are in [D11](.worklog/README.md).
- **Chaos panel.** Start with `UFORM_CHAOS=1` and a panel appears where you can make calls time out, hit a rate limit or overload, return malformed JSON, name a skill outside the catalog or refuse, then watch the fallback. Injected faults are per user and never open the shared circuit.
- **No key at all.** Every call comes back `:disabled`, and each block shows its fallback marked "AI is off".

## Architecture

```mermaid
flowchart LR
    LV["LiveViews: Today, Gaps, Path, Progress, Profile, Domain"]
    P["Profiles"]
    PA["Paths"]
    C["Coach"]
    PL["Planning core, pure"]
    CAT["Skills catalog"]
    LLM["Uform.LLM facade: budget, fuse, throttle, timeout"]
    AN["Anthropic adapter"]
    FK["Fake adapter"]
    CH["Chaos adapter"]
    DB[("PostgreSQL")]

    LV --> P
    LV --> PA
    LV --> C
    P --> PL
    PA --> PL
    PL --> CAT
    C --> CAT
    C --> LLM
    C --> PA
    LLM --> AN
    LLM --> FK
    LLM --> CH
    P --> DB
    PA --> DB
    LLM --> DB
```

LiveViews stay thin and call contexts. Contexts own the Repo and take a `%Scope{}` first. `Uform.Planning` is pure: plain structs in, plain structs out, no Repo and no IO. The coach reaches the model only through the `Uform.LLM` facade.

Supervision tree, in start order: Telemetry, Repo, DNSCluster, PubSub, `Task.Supervisor`, `Uform.LLM.Chaos`, the rate limiter, then the Endpoint, under one `one_for_one` supervisor.

Where things live:

- `lib/uform/accounts`: users, sessions, guests and scopes
- `lib/uform/skills`: the catalog, the skill graph and goal templates
- `lib/uform/profiles`: skills, goals and availability
- `lib/uform/planning`: the pure core: gap analysis, estimates, planner, scheduler, replanner and diff
- `lib/uform/paths`: stored path versions, steps, sessions and progress
- `lib/uform/coach`: LLM requests, prompts, schemas, validation and fallbacks
- `lib/uform/llm`: the behaviour, adapters, circuit and call log
- `lib/uform/demo`: the Alex persona; `lib/mix/tasks`: `uform.plan`, `uform.demo.reset`, `uform.llm.record`
- `lib/uform_web/live`: one LiveView per screen
- `priv/catalog`: the skill data files

## Run it locally

Prerequisites:

- Elixir 1.20 / Erlang OTP 29, as pinned in `.tool-versions`. Install them with asdf or mise, or with the official installer: `curl -fsSO https://elixir-lang.org/install.sh && sh install.sh elixir@1.20.5 otp@29.1.3`.
- PostgreSQL 14 or newer on `localhost:5434`, with user `postgres` and password `postgres`. Postgres.app or Docker both work. To use another port, `export PGPORT=5432` before the commands below, so `mix setup` and `mix phx.server` both use it.

```bash
git clone https://github.com/rmanasyan/uform && cd uform
mix setup            # git hooks, deps, database, migrations, seeds, assets
mix phx.server       # then open http://localhost:4000
```

To enable the AI features, create a `.env` file in the project root (it's gitignored):

```bash
ANTHROPIC_API_KEY=your-key-here
```

Without a key, uform still works: every AI feature falls back to deterministic output and tells you so.

### Try the demo, or sign in as Alex

Open the landing page and click **Try the demo**. It starts a guest as the persona Alex, a six-year frontend developer moving to Elixir, with no sign-up.

`mix setup` also seeds a learner, `alex@example.com`. Open `/users/log-in`, enter that address, then open the login link from `/dev/mailbox`.

```bash
mix uform.demo.reset            # put that learner back to Alex as of today, keeping written coach answers
mix uform.demo.reset --fresh    # the same, and drop the coach answers too
mix uform.plan --persona alex   # print the gaps and the path in the terminal
```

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

uform was built with Claude Code, following a PRD and per-milestone plans.

- **Plan:** [`docs/PRD.md`](docs/PRD.md) holds the five capabilities and the architecture. Each milestone has a task plan in [`docs/plans/`](docs/plans/).
- **Decisions:** [`.worklog/README.md`](.worklog/README.md) logs each real choice, why, and the agent's role. Every commit that carries one ends with a `Decision: Dn` trailer, which `.githooks/commit-msg` enforces. `scripts/decisions.sh` lists the commits for each decision.
- **Agent logs:** sanitized session logs are in [`agent-logs/`](agent-logs/README.md). `scripts/check_logs_clean.sh` checks them for leaks in pre-commit and CI.
- **Agent setup:** [`CLAUDE.md`](CLAUDE.md), [`AGENTS.md`](AGENTS.md), [`.mcp.json`](.mcp.json) (Tidewave MCP for agents) and [`.claude/`](.claude/). The reviewers are [`elixir-reviewer`](.claude/agents/elixir-reviewer.md), [`qa-verifier`](.claude/agents/qa-verifier.md), [`ui-reviewer`](.claude/agents/ui-reviewer.md) and [`worklog-scribe`](.claude/agents/worklog-scribe.md). The commands are `/decision`, `/gate`, `/ui-review` and `/export-logs`.
- **Demo:** the video [script](docs/demo/script.md) and [run-sheet](docs/demo/run-sheet.md).
- **Deploy:** [`docs/DEPLOY.md`](docs/DEPLOY.md).
