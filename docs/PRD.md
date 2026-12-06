# uform: PRD and build roadmap ("Go beyond your stack", Proxify hackathon)

> Approved on day 2 (Sat 5 Dec 2026) after a brainstorming session with the coding agent. Agents and subagents use it as their roadmap: each milestone below gets its own detailed task plan (superpowers:writing-plans) before any code is written.

## Context

- **Challenge:** build a service that takes a developer's skills and a goal (a role, a project or a new stack) and returns a personal learning path to work through step by step. It has to be built with coding agents, in a stack far from your own.
- **Distance:** Far, so Rust or Elixir. **Chosen stack: Elixir + Phoenix LiveView.** Your home stack is TS/JS frontend.
- **Deadline:** Wed 9 Dec 2026, 09:00 CET. We aim to submit on Tue 8 Dec in the evening, which leaves the night as a buffer. Results come Mon 14 Dec. First prize is €1500.
- **How it's scored:**
  1. The video shows all 5 core capabilities working.
  2. How idiomatic the Elixir code is.
  3. How well the agent feature works, including when an LLM call fails.
  4. The agentic engineering practice, reviewed from the agent files and session logs.
  - Extensions only break ties between shortlisted entries.
- **Inputs:**
  - The starter kit at `~/Code/ygitrepos/go-beyond-your-stack-starter/`: `README.md`, `skills.json` (100 skills, where `parent_id` is a category, not a prerequisite), `.worklog/README.md` and `STACK_TIERS.md`.
  - The kit's git history holds an earlier, stricter brief. We meet it too, because judges likely have it in mind: a time budget, prerequisites first, the LLM only where plain code can't do the job, a token limit on every LLM call, and a visible fallback when a call fails.
- **Rules that matter:**
  - Solo entry; first commit after kick-off (Dec 4, 09:00).
  - Never commit a secret.
  - Don't squash, rebase or force-push.
  - Decision log under 200 lines. Every decision gets an ID, is logged no later than the commit with the first code that carries it out, and every commit that carries it out gets a `Decision: Dn` trailer on its last line(s).
  - Session logs submitted with paths, emails and account IDs removed.
  - Video up to 3 minutes, screen recording only.
- **Machine today:**
  - Missing: Elixir, Erlang, Rust, Homebrew, Docker.
  - Present: Postgres.app (psql 18.7), sqlite3, node 26, and `gh` logged in.
- **Starting point:** `~/Code/uform` is empty and not yet a git repo. It becomes the repo.

## Product

**uform**: "you + form". You shape yourself and your knowledge, through learning shaped around you.

- **Who it's for:** a developer moving into a new role, project or stack. The demo persona is fictional: *Alex*, a frontend dev with 6 years of TypeScript, React, Next.js, CSS and Jest, who wants to become an *Elixir backend developer*. This mirrors your own story without any personal data.
  - Alex's goal mixes kit skills (PostgreSQL, SQL, Docker, REST API, Git, Linux, GitHub Actions) with added ones (Elixir, Phoenix, Ecto, OTP, LiveView, ExUnit).
  - The UI tags added skills as "added to the kit graph".
- **Signature 1: skip what you know (transfer-aware).**
  - Existing skills shorten or skip steps in the new stack, and every saving is explained. Example: "React state and props → LiveView assigns: −35%".
  - A deterministic transfer table sets the discount. The LLM explains it, and can propose a bounded adjustment that code clamps.
- **Signature 2: fits your real life.**
  - The path is planned as short sessions (default 20 minutes, "before standup") on the days you choose.
  - Missing a day reschedules without guilt, and you see the impact right away: the new finish date and whether you're still within budget.
- **Goals:**
  - All 5 capabilities are demo-solid.
  - The code reads as idiomatic Phoenix/OTP.
  - The LLM does real work and degrades visibly and gracefully.
  - The agentic practice is easy for reviewers to follow.
- **Non-goals:** social login and teams; mobile apps; a content library (we link to official docs, we don't host courses).
- **Anti-goals:** each of these counts as failure even if the app technically works.
  - A thin chat wrapper.
  - LLM output that names skills outside uform's catalog, or breaks prerequisite order. The catalog is the kit graph plus our added skills, which the current brief allows ("additional skills can be added").
  - The app getting stuck or blank when the LLM is down.
  - A worklog written at the end.
  - Personal data in the repo or logs.

### Five core capabilities and acceptance criteria (each is shown on video and covered by tests)

| # | Capability | Done when |
|---|---|---|
| C1 | Skill profile | Create or edit a profile: skills with level 0–4 and years of use, overall experience, a goal (role, project or stack, picked from a template or typed as free text), and availability (hours per week, session length, days, optional deadline). It persists across restarts. |
| C2 | Gap analysis | For the goal, it lists the missing graph skills as current → target level, each with its reason ("goal requires" / "prerequisite of X"). Skills you already know show separately, with the transfer reason. You can **add** a skill (from the catalog or a new custom one) and **remove** one, and the list updates live. Removing a prerequisite warns you, then treats that skill as already known. |
| C3 | Learning path | Steps are in order with prerequisites first (an invariant). Each step shows its estimate and any transfer discount. You see the total time, the finish date for the Sprint, Steady and Gentle paces, and whether it fits the budget, with suggestions when it doesn't. |
| C4 | Progress check | Marking a step done shows the next step and recalculates the remaining time and finish date. A missed session reschedules from today. A path change (goal edited, skill added or removed) creates a new path version: done steps are kept, and a diff shows what was added, removed or moved, plus the change in hours and finish date. |
| C5 | Agent feature | The LLM: (a) interprets a free-text goal into graph skills; (b) writes per-step transfer notes, a bounded shorten/skip suggestion and a 20-minute micro-task. Each study session also gets its own card: a topic, a task and a pick-one check, from a per-step topic list; (c) explains a replan in plain words; (d) runs a readiness check, generating a 3-question quiz and grading your free-text answers, which "tells when a step is done". Every call has a token limit. When a call fails, a visible badge appears, a deterministic fallback takes over, and the app keeps working. A chaos toggle shows this live. |

## Decisions already made (this session)

| By | Decision |
|---|---|
| You | Stack: Elixir + Phoenix LiveView (over Rust + Axum). |
| You | Signature features: skip what you know, and fits your real life. "Argue with the agent" is dropped. |
| You | Scope: the developer graph is the core. "Any domain" (photography, swimming, languages) is an extension, and the domain model is generic from day 1. |
| You | Video: I write the script, seed data and run-sheet; you record with an English voiceover. |
| You | Your time: 2–4 h/day, at milestone checkpoints (gates). |
| You | LLM: `claude-opus-5-5` by default, set by env (`UFORM_LLM_MODEL`). |
| You | Repo: public GitHub `uform` under your account, created today, pushed daily. |
| You | Extensions: deploy to your VPS with **Dokploy**; skill-graph visualization; .ics + Markdown export; any-domain packs. |
| You | Commit identity: your real name with your GitHub noreply email, set repo-local only (built from `gh api user`). |
| You | Gates are **non-blocking reviews**. Agents keep going and stop only for outward actions that aren't pre-approved. |
| You | Pre-approved: installing Elixir/OTP with the official script, `gh repo create uform --public` plus daily pushes to main, and unattended agent runs within the allowlist. Still asked at the time: deploy changes and the final submission. |
| You | Deploy target `uform.mnsn.pro` (you create the DNS record). Dokploy is set up through its API, with access you give when I ask. |
| You | A new Anthropic API key for this project: I prepare the Console page in your browser; you create the key and paste it. |
| My call | Postgres via Ecto. It's the Phoenix default and gives JSONB plus fast async test sandboxes; Postgres.app is already installed. |
| You | **Auth:** Phoenix 1.8 `mix phx.gen.auth` (magic link, optional password, scopes), so your profile and progress sit behind your email login. A **"Try the demo"** button creates an isolated guest account seeded with persona Alex, so judges skip email. Production mail goes through your **iCloud SMTP** (Swoosh SMTP adapter); dev uses `/dev/mailbox`. |
| My call | Raw HTTP to the Claude API via Req, because no official Elixir SDK exists. |
| My call | Graph algorithms written by us in pure Elixir (no graph library), property-tested. |
| My call | Graph visualization as server-rendered SVG in HEEx, laid out in Elixir. No JS graph library. |
| You | **No daisyUI:** a custom design system (Tailwind v4 tokens plus our own HEEx components), owned and easy to change. |

## Architecture

**Shape:** a functional core with an imperative shell. Pure planning modules take plain structs. Phoenix contexts own persistence. LiveViews are thin. LLM work runs in supervised async tasks (LiveView `start_async`/`assign_async`), behind a behaviour.

```
lib/uform/
  accounts/      From phx.gen.auth: User, UserToken, Scope, UserNotifier (Swoosh). Plus
                 create_guest/0 and seed_demo_for/1 (copies persona Alex into a guest).
                 Every other context takes `%Scope{}` first and filters by user_id.
  skills/        Skills context. Catalog: compiled at build time from priv/catalog/* into structs
                 (Skill, Prerequisite, Affinity, GoalTemplate); no catalog tables, no loader.
                 Schema: CustomSkill (a user's own or AI-added skills, origin user / ai).
                 Graph: a pure lookup struct (requires, affinities_to, acyclic?/1);
                 Graph.put_skills merges custom skills into the catalog graph before planning.
  profiles/      Profiles context. Schemas: Profile, ProfileSkill, Goal, GoalSkill (with user overrides).
  planning/      PURE: GapAnalysis, Estimator, Planner (priority Kahn topo sort),
                 Scheduler (sessions -> finish date, budget fit), Replanner (old vs new -> %Diff{}).
                 Uform.Planning.build/1 runs gaps -> plan -> paces in one call (%Outcome{}).
  paths/         Paths context. Schemas: LearningPath (versioned), PathStep, StudySession.
                 Functions: create_version, mark_done, mark_missed, next_step.
  coach/         Agent feature: interpret_goal, transfer_notes, explain_replan, readiness_check,
                 draft_domain_pack. Prompts (pure, tested). Output schemas (Ecto embedded,
                 changesets validate LLM JSON). Fallback (deterministic stand-ins).
  llm/           Uform.LLM: behaviour + facade (budget, circuit breaker, telemetry, timeout).
                 Adapters: LLM.Anthropic (Req), LLM.Fake (fixtures), LLM.Chaos (fault injection wrapper).
                 LLM.Error: reason :: :timeout | :rate_limited | :overloaded | :unauthorized |
                 :invalid_output | :refused | :max_tokens | :circuit_open | :budget_exceeded | :disabled.
  exports/       Ics, Markdown.
lib/uform_web/
  live/          ProfileLive (list + wizard), GapsLive, PathLive, TodayLive, ProgressLive,
                 DomainLive (extension), CoachComponent, GraphComponent (SVG).
  components/    core_components + uform_components (level_picker, step_card, budget_meter,
                 ai_badge, diff_list).
  controllers/   ExportController (.ics, .md).
```

**Supervision tree:** Repo, PubSub, Telemetry, `Task.Supervisor` (Uform.TaskSupervisor), `:fuse` installed at boot for the LLM circuit, Endpoint. Hammer rate limiting is added for the deployed demo.

**Data model:**

| Table | Columns |
|---|---|
| `custom_skills` | user_id, key, name, category_key, complexity, origin: user / ai, prerequisites (jsonb `[{key, min_level}]`). Catalog skills, edges and goal templates are compiled from `priv/catalog/`, not stored. |
| `users`, `users_tokens` | From phx.gen.auth. `users.email` is nullable, with a `guest` flag and `guest_expires_at`. Expired guests are purged daily. |
| `profiles` | user_id, display_name, experience_years, weekly_minutes, session_minutes, study_days[], pace, deadline, timezone (kept at its `Etc/UTC` default and not editable; "today" comes from the browser) |
| `profile_skills` | profile_id, skill_key, level 0..4, years |
| `goals` | profile_id, kind, title, description, source: template / ai / keywords, active |
| `goal_skills` | goal_id, skill_key, target_level, origin: template / ai / user, excluded |
| `learning_paths` | profile_id, goal_id, version, status: active / superseded, total_minutes, finish_on, budget_snapshot, diff (jsonb) |
| `path_steps` | path_id, position, skill_key, from_level, to_level, est_minutes, base_minutes, discount, discount_reason, experience_factor, status: pending / done / skipped, done_at, coach (jsonb) |
| `study_sessions` | path_id, step_id, on_date, minutes, status: planned / done / missed |
| `llm_calls` | user_id, kind, model, input_tokens, output_tokens, latency_ms, outcome, error_reason. Used for observability and the token budget. `user_id` references users with `on_delete: :nilify_all`, so purging guests keeps the global daily-budget accounting. |

**Domain rules (all deterministic and explainable):**

- **Levels:** 0 none, 1 aware, 2 working (builds with docs), 3 proficient (independent), 4 expert (leads or teaches).
- **Catalog:**
  - `priv/catalog/dev/skills.json`: the kit file, verbatim.
  - `extensions.exs`: added skills such as Elixir, Phoenix, LiveView, Ecto, OTP, ExUnit, Rust, Cargo, Tokio, flagged as added.
  - `prerequisites.exs`: curated edges, for example TypeScript ← JavaScript, Next.js ← React.js, Kubernetes ← Docker + Linux, LiveView ← Phoenix ← Elixir.
  - `affinities.exs`: transfer factors, for example React.js → LiveView 0.35, TypeScript → Rust 0.2, Jest → ExUnit 0.4.
  - `goals.exs`: about 8 roles, 4 projects and 6 stacks.
- **Gap:**
  - required = the goal skills at their target levels, plus the prerequisite closure (each edge's min_level, default 2), minus excluded skills.
  - missing = required skills where the current level is below the target.
  - Each gap carries reasons.
- **Estimate:**
  - Hours per level band are 0→1: 2, 1→2: 8, 2→3: 20, 3→4: 40, multiplied by the skill's complexity.
  - Then × (1 − transfer discount) × an experience factor.
  - Transfer discount = the highest affinity × (level ÷ 4) across the skills you know by that step (your levels, raised by the steps before it in the path), capped at 0.6.
  - The experience factor is 1.2 below 1 year, 1.0 for 1–3 years, 0.9 for 3–7 years and 0.85 above that.
  - If the estimate drops under 30 minutes, the step is skipped with the reason shown.
- **Planner:** a topological sort with a priority queue. The tie-break order is goal importance, then a lower estimate, then the name.
  - Property-tested invariants: prerequisites always come first; every skill appears at most once; no step for a skill already at its target; the total equals the sum of the steps.
- **Scheduler:** splits the steps into sessions on your study days, starting from the from-date. The pace multipliers are Sprint 1.5×, Steady 1× and Gentle 0.6× of your weekly minutes. It gives the finish date and fits or over budget against your deadline, with suggestions: switch pace, drop optional skills, or extend the deadline.
- **Replanner:**
  - Done steps are never touched. Pending steps are replanned from today.
  - A missed session shifts the rest of the schedule forward with no penalty.
  - The result is a new path version, with `%Diff{added, removed, moved, delta_minutes, delta_finish_days}`.

## Agent feature (C5): where the LLM does what plain code can't

| Call | Input → output | Limits | Fallback when it fails |
|---|---|---|---|
| `interpret_goal` | Free-text goal → `{kind, title, skills:[{key, target_level, why}], unknown_terms}`. Skill keys are an **enum** in the JSON schema. | max_tokens 2048, effort low | Keyword and template matcher. Badge: "Matched by keywords". |
| `transfer_notes` | Step plus known skills → `{carries_over[], differs[], pitfalls[], adjust:{action: keep / shorten / skip, pct ≤ 30}, micro_task, doc_links (allow-listed official doc domains only)}` | max_tokens 3000, effort low | Templated notes built from the affinity table. Badge: "Standard notes". |
| `step_syllabus` | Step plus known skills, session count and what earlier steps already said → `{topics:[{title, goal, sessions, carry:{from, note}}]}` (≤12 kept, sessions re-normalized by code) | max_tokens 2048, effort low | Standard phases sized to the step, each card the standard session. Badge: 'Standard session'. |
| `topic_cards` | One topic of the list plus earlier tasks and session length → up to 4 cards `{idea, task, doc_url, check:{question, choices[3–4], answer, why}}` | max_tokens 2048, effort low | One card per session from the topic, with a write-it-down check. Badge: 'Standard session'. |
| `explain_replan` | `%Diff{}` plus context → 2–4 sentences | max_tokens 1024, effort low | A sentence built from the diff fields. |
| `readiness_check` | Step → 3 questions; then answers → `{pass?, feedback[]}` | 2048 each | A manual "Mark done" with a self-check list. |
| `draft_domain_pack` (extension) | Topic → skills, edges and hours for a new domain | 4096, effort medium | Error shown; you can build the pack by hand. |

**Rules:**

- **Request:** raw HTTP `POST /v1/messages` via Req, with headers `anthropic-version: 2026-10-21` and `x-api-key` from `ANTHROPIC_API_KEY` (read in `runtime.exs`, never committed).
- **Structured output:** structured outputs (`output_config.format`, JSON schema). The output is also re-validated with an Ecto embedded-schema changeset, and any skill not in the graph is rejected.
- **Bounds:** code clamps every LLM adjustment (for example `shorten ≤ 30%`), and the planner rechecks the invariants.
- **Model settings:** Opus 5.5 always thinks adaptively; depth is set with `output_config.effort`. Never send `budget_tokens`, sampling parameters or assistant prefill. Check `stop_reason` (`refusal`, `max_tokens`) before reading the content.
- **Resilience:**
  - The LiveView `start_async` timeout is 20 s.
  - Req retries transient errors (429, 529, 5xx) at most twice, respecting `retry-after`.
  - A `:fuse` circuit opens after 3 failures within 30 s and stays open for 30 s.
  - A daily token budget (`UFORM_LLM_DAILY_TOKENS`) is enforced from `llm_calls`.
  - The last good result is cached in `path_steps.coach`.
- **Visibility:** each AI block shows a status (AI / cached / fallback with the reason). Telemetry events `[:uform, :llm, …]` feed a LiveDashboard page with calls, latency, failures and tokens.
- **Chaos toggle:** `UFORM_CHAOS=1` (dev and the demo deploy) shows a panel to inject a timeout, 429, 529, malformed JSON, an off-graph skill or a refusal. The demo flips it on camera.

## UI/UX

- **Stack: our own design system, no daisyUI.** LiveView plus Tailwind v4 only. We own every component, so the design is easy to change.
  - **Remove daisyUI:** take the plugin and theme out of `assets/css/app.css`, delete `assets/vendor/daisyui*`, and rewrite the generated `core_components.ex` with our own Tailwind classes. The generated auth pages are restyled the same way.
  - **Design tokens:** colors (light only, through CSS variables; no dark theme, D9), type scale, spacing, radius, shadows and motion durations/easings, defined in `@theme` in `app.css`. Components only use tokens, never raw hex values.
  - **Components:** our own HEEx function components in `uform_components.ex`, for example button, field, level_picker, skill_chip, step_card, budget_meter, ai_badge, diff_list, timeline, sheet/modal and toast. Heroicons stay (Phoenix bundles them).
  - **Living style guide:** a dev-only `/dev/styleguide` LiveView shows every component in every state, so design iteration is quick and the qa-verifier can screenshot it.
  - **Direction:** set by the `frontend-design` skill before the first screen: calm and focused, a "personal trainer for skills", distinctive rather than templated. Polish passes use `emil-design-eng` and `web-animation-design` for micro-interactions, with `prefers-reduced-motion` respected.
  - **Re-direction (M3.5):** the first pass read as generated, so after M3 a full Hallmark redesign (`/hallmark redesign`) re-sets the system, the screens, the wordmark (one face, the "u" in the accent colour) and the favicon, keeping every route, `id` and test. `ui-reviewer` reviews every significant UI change from then on.
  - **Quality bar:** WCAG AA contrast, full keyboard use, visible focus rings, responsive down to 375 px, and skeleton loaders for anything async.
- **Screens:**
  - **Profiles:** list and create.
  - **Wizard:** skills with search and a level picker, then the goal (template or "describe it"), then availability.
  - **Gaps:** grouped list with reasons and transfer badges, add/remove, and a toggle to the **Graph** SVG.
  - **Path:** timeline, pace switcher, budget meter.
  - **Today:** the session card.
  - **Progress:** done and remaining, versions with diffs.
  - **Domain** (extension).
  - **Exports.**

```
┌ Today · Tue 8 Dec ──────────────────────── Steady · on track ┐
│ 20-min session 3/41: Ecto changesets  (from Phoenix → Ecto)  │
│ ↳ carries over: form validation in React Hook Form    [AI ✓] │
│ Micro-task: write a changeset for a signup form              │
│ [ Done ]  [ Check me ]  [ Skip ]  [ I missed yesterday ]     │
│ Remaining 38h · finish 2 Feb (deadline 15 Feb) ████████░░ 72% │
└──────────────────────────────────────────────────────────────┘
```

## Engineering approach (agentic)

- **Workflow:** this PRD → one superpowers:writing-plans plan per milestone (`docs/plans/`) → superpowers:subagent-driven-development (a fresh subagent per task) → TDD on the pure core → requesting-code-review → verification-before-completion → a milestone **gate** where you review. Work stays small, with frequent commits and a push at least daily.
- **Agent files committed to the repo:**
  - `CLAUDE.md`: the project rules, the decision-trailer rule and the gates. It imports `@AGENTS.md`, which `phx.new` generates with the Phoenix/Ecto/LiveView usage rules.
  - `.claude/settings.json`:
    - permissions allowlist (mix, git read-only commands, gh).
    - **PostToolUse** hook that runs `mix format` on any edited `.ex`, `.exs` or `.heex` file.
    - **Stop** hook that runs `mix compile --warnings-as-errors` when `lib/` changed.
  - `.claude/agents/`:
    - `elixir-reviewer`: reviews for idiomatic Elixir/OTP and context boundaries.
    - `qa-verifier`: drives the app in the browser against the C1–C5 criteria and takes screenshots.
    - `ui-reviewer`: reviews screens like a product designer (hierarchy, layout, states, copy, accessibility, generated tells) from screenshots at desktop and 375 px.
    - `worklog-scribe`: drafts terse Dn entries and checks trailer coverage.
  - `.claude/commands/`:
    - `/decision`: adds the next Dn block.
    - `/gate <M>`: runs precommit, the reviewer, qa-verifier and (for UI milestones) ui-reviewer, syncs worklog commits, and summarizes for you.
    - `/ui-review <routes | changed>`: runs ui-reviewer after a significant UI change, fixes what it finds, and reviews once more.
    - `/export-logs`.
  - `.mcp.json` pointing at **Tidewave** (`/tidewave/mcp`, dev only), so agents can eval code, run SQL, read docs and logs in the running app.
  - `.githooks/` (enabled with `git config core.hooksPath .githooks`).
- **Decision trailers (enforced):**
  - The `.githooks/commit-msg` hook:
    - Fails if any `Decision: Dn` trailer has no `### Dn.` heading in the **staged** `.worklog/README.md`.
    - Fails if the Decision trailers aren't the final lines. They go after `Co-Authored-By`.
    - Warns, without blocking, when `lib/`, `test/`, `config/`, `priv/` or `assets/` changed and there's no trailer, and lists the open decisions.
  - `.githooks/pre-commit` runs:
    - `mix format --check-formatted`.
    - A secret scan (`sk-ant-`, `.env`).
    - A worklog line count (fails at 200 or more lines).
  - `scripts/decisions.sh`: for each Dn it lists the commits from `git log --grep "Decision: Dn"`, flags decisions with no commits, and fills each entry's **Commits:** field.
- **Testing:**
  - **Pure core:** ExUnit plus doctests plus StreamData properties for the invariants above.
  - **Contexts:** DataCase.
  - **LLM adapter:** `Req.Test` stubs for success, 429→retry, 529, timeout, malformed JSON, `max_tokens`, `refusal` and off-graph output.
  - **Coach:** Mox against the `Uform.LLM` behaviour.
  - **UI:** LiveViewTest for each C1–C5 flow.
  - **Live API:** a smoke test tagged `@tag :live_llm`, excluded by default. No live calls in CI.
- **Quality:** `mix precommit`, the alias Phoenix 1.8 ships, extended to run compile with warnings as errors, unused-dependency unlock, format, Credo `--strict`, Sobelow and the tests. Dialyzer runs if time allows. GitHub Actions runs on every push with a Postgres service.
- **Secrets:**
  - `.env` and `.env.deploy` are gitignored.
  - In dev, the app loads `.env` itself in `config/runtime.exs` (the `dotenvy` library). The key is **never exported in the shell that runs Claude Code**, so Claude Code keeps billing your plan, not the key.
  - `.claude/settings.json` denies `Read(.env*)`, so secret values never land in the session logs.
  - In production, every secret comes from Dokploy env vars.

## Milestones (gates are your 2–4 h/day review points; times are CET)

- Each task has acceptance criteria plus tests. Every commit carries the trailers of the decisions it implements.
- **Gates don't block.** At each gate, agents post a summary with screenshots and the commands to try, then start the next milestone. Anything you flag becomes a fix task at the front of the queue.
- **Your hands-on items:**

| When | What you do |
|---|---|
| Tonight | Skim the PRD and agent setup (Gate A) |
| Sun | Create the Anthropic key and paste it into `.env`; review Gates B and C |
| Mon | Gates D, D.5 (the redesign's before and after) and E; DNS for `uform.mnsn.pro`; Dokploy API key into `.env.deploy` |
| Mon night / Tue | Paste the Dokploy secrets; Gate F |
| Tue | Rehearse, record and upload the video; Gate G; press Submit |

**M0 · Bootstrap (Sat 5 Dec, day 2): Gate A tonight**

1. Install the toolchain (pre-approved). Use the official elixir-lang.org `install.sh` (precompiled OTP + Elixir, latest stable), then `mix archive.install hex phx_new`. Check Postgres.app is running.
2. In `~/Code/uform`:
   1. `mix phx.new . --app uform --binary-id`, then git init.
   2. Set the repo-local `user.name` to your real name and `user.email` to `<id>+<login>@users.noreply.github.com` from `gh api user`. Do this **before the first commit**.
   3. Copy in the kit files: skills.json → `priv/catalog/dev/`, the worklog template → `.worklog/README.md` (delete its example).
3. Write the docs and agent setup: this PRD as `docs/PRD.md`, the README skeleton (names the stack, how to run locally), `CLAUDE.md`, `.claude/*`, `.githooks/*`, `scripts/decisions.sh`, CI workflow, Tidewave, extended `mix precommit`.
4. Worklog D1–D3, then the first commits, tagged.
5. `gh repo create uform --public` and push (pre-approved). CI goes green.
6. **Anthropic key** (any time before M4, ideally Sunday):
   1. I open the Console's API-keys page in your Chrome.
   2. You create a key named `uform-hackathon` and paste it into `~/Code/uform/.env` as `ANTHROPIC_API_KEY=…`.
   3. Optionally, set a monthly spend limit on the workspace.
   - I never read or type the key.

*Gate A:* you skim the PRD and agent setup.

**M1 · Pure planning core (Sun 6 Dec AM, day 3)**

1. Catalog files and loader: extensions, prerequisites, affinities, goals.
2. `Skills.Graph` with closure, topo and acyclic.
3. GapAnalysis, Estimator, Planner, Scheduler, Replanner, written TDD with properties.
4. A `mix uform.plan --persona alex` task that prints gaps and the path.

*Gate B:* you read the printed plan for Alex and sanity-check the order and hours. Decisions D4–D6.

**M2 · Accounts and persistence (Sun 6 Dec, day 3)**

1. **First**, run `mix phx.gen.auth Accounts User users` (LiveView). Then:
   - Allow guest users without an email.
   - Add a "Try the demo" route that creates a guest and seeds persona Alex.
   - Add the guest purge job.
   - Keep the generated auth tests passing.
2. Migrations, schemas and the contexts (Profiles, Paths), all scoped. Versioned paths and sessions.
3. Seeds for persona Alex, with some progress already made.
4. A test that one user can't read or change another user's data.

Decisions D7 and D8.

**M3 · LiveView UI for C1–C4 (Sun 6 Dec PM – Mon 7 Dec AM)**

1. Design system first:
   - Set the direction with the frontend-design skill.
   - Remove daisyUI and define the tokens.
   - Rewrite core_components and build uform_components.
   - Build `/dev/styleguide`.
2. Build Wizard, Gaps (add/remove), Path (pace, budget), Today/Progress (done, missed, replan diff).
3. Write LiveViewTests.

*Gate C (Sun evening):* click through the wizard and gaps. *Gate D (Mon midday):* C1–C4 are done. Decision D9.

**M3.5 · Hallmark design pass (Mon 7 Dec, day 4, after Gate D)**

1. A full Hallmark redesign (`/hallmark redesign`) of the landing page and every app screen. It keeps every route, field, handler, `id` and test, and edits no test to pass.
2. A theme dealt by Hallmark, mapped onto our existing token names; self-hosted fonts; the system locked into `docs/design.md`.
3. A new wordmark (one face and weight, the "u" in the accent colour) and a favicon (`favicon.svg`, `favicon.ico`, `apple-touch-icon.png`).
4. A dev-only `/dev/sign-in` route so Hallmark's linter and `ui-reviewer` can render screens behind sign-in.
5. The sweep: Hallmark's lint with no Floor failures and nothing dropped, `ui-reviewer` as the finish review, `qa-verifier` on C1–C4.

*Gate D.5:* you compare before and after in `.hallmark/compare.html` and click through the redesigned screens. Decision D9 (revised). Plan: `docs/plans/2026-12-05-m3.5-design.md`.

**M4 · Agent feature C5 (Mon 7 Dec, day 4)**

1. `Uform.LLM` with the Anthropic, Fake and Chaos adapters, budget, fuse and telemetry.
2. The coach calls with schemas and fallbacks.
3. The UI badges and chaos panel, and the LiveDashboard LLM page.
4. Record fixture responses (sanitized) for the tests.

*Gate E (Mon evening):* watch a live run and a chaos run. Decisions D10–D11.

**M5 · Extensions (Mon night – Tue 8 Dec AM, day 4–5)**

1. Graph SVG.
2. .ics and Markdown export.
3. Any-domain packs: the LLM draft is validated as acyclic, size-capped and reviewed by you, then runs through the same pipeline.
4. **Dokploy at `uform.mnsn.pro`:**
   1. Generate the release Dockerfile with `mix phx.gen.release --docker`, with migrations running on start.
   2. When I ask, you put a Dokploy API key in the gitignored `.env.deploy` and create the DNS record for `uform.mnsn.pro`. I use the key only as `$DOKPLOY_API_KEY` in API calls, never echoed.
   3. Through the Dokploy API I create:
      - the `uform` project;
      - a Postgres service;
      - an application with the GitHub source, Dockerfile build, auto-deploy on push to main, and the domain `uform.mnsn.pro` with HTTPS;
      - the non-secret env vars: `PHX_HOST`, `UFORM_LLM_MODEL`, `UFORM_LLM_DAILY_TOKENS`, `UFORM_CHAOS`.
   4. **You paste the secrets** into the Dokploy UI: `ANTHROPIC_API_KEY`, `SECRET_KEY_BASE` (you generate it with `mix phx.gen.secret`), `DATABASE_URL` (the internal URL from the Dokploy Postgres page), the iCloud SMTP values (`SMTP_USERNAME`, `SMTP_PASSWORD` as an app-specific password, `MAIL_FROM`), and optionally `UFORM_ACCESS_CODE`.
      - `runtime.exs` configures `Swoosh.Adapters.SMTP` for `smtp.mail.me.com:587` with STARTTLS, peer verification and SNI.
      - Smoke-test it by sending a magic link to your own address.
   5. `docs/DEPLOY.md` records all of this so the setup can be reproduced.
   6. Add Hammer per-IP limits on the LLM actions and on `POST /demo` (each call creates and seeds a guest), plus the daily token cap and an optional access code for AI features.

*Gate F:* the deployed URL works, including a magic-link login and the guest demo. Decisions D12–D13.

**M6 · Polish and submission (Tue 8 Dec, day 5)**

1. qa-verifier runs the full demo script locally and on the deploy.
2. README final: stack, run steps, env, architecture sketch, screenshots.
3. Demo materials: `docs/demo/script.md` (timed to ≤3:00) and a run-sheet with a seeded reset (`mix uform.demo.reset`).
4. **You record and upload** the video (YouTube unlisted or Loom).
5. Worklog: the "Looking back" lines and the About table. `scripts/decisions.sh` shows full coverage.
6. `/export-logs`: the sanitized logs go in `agent-logs/`, and the leak check passes.
7. A fresh-clone run test following the README.
8. Draft the form fields: project name, short summary, full description, repo link, video link, stack = Elixir. **You press Submit.**

*Gate G (Tue evening).*

**Priorities if time runs short:** P0 is C1–C5 plus failure handling. P1 is the readiness check, `explain_replan`, the graph SVG and the deploy. P2 is any-domain packs and exports. Cut from the bottom.

## Planned decision register (IDs in the order they're made; ≤11 lines each, to stay under 200)

D1 Stack (Elixir/Phoenix LiveView vs Rust/Axum) · D2 Agentic workflow and agent files (PRD → plans → subagents, hooks, Tidewave, trailer hook) · D3 Testing and quality strategy (TDD core, StreamData, Req.Test/Mox, CI) · D4 Curriculum as versioned data files compiled into a pure graph; DB holds only user data and custom skills · D5 Levels, estimation and transfer model · D6 Planner: our own priority topological sort in a pure core · D7 Accounts: phx.gen.auth with scopes, a guest demo and iCloud SMTP (vs guest-only or a passcode) · D8 Postgres, versioned paths, done steps immutable · D9 LiveView UI with a custom design system (no daisyUI: Tailwind tokens plus our own components and a style guide); server-side SVG graph · D10 LLM via raw HTTP (Req) behind a behaviour, structured outputs with an enum for skill keys, Opus 5.5, per-call token limits · D11 LLM failure strategy (async timeouts, retries, fuse, validation, deterministic fallbacks, visible status, chaos) · D12 Deploy on your VPS with Dokploy, and abuse guards · D13 Any-domain packs via LLM draft, then validation, then your review.

That's 13 entries at about 11 lines each, plus the headers, which comes to roughly 190 lines. Keep every field to one line, and the pre-commit hook fails at 200.

Each entry records "Agent's role" honestly, including your steering in this session: you picked the stack, the signatures, the scope and Dokploy.

## Submission suite

| Item | Where |
|---|---|
| Repo | Public `uform`, unsquashed history |
| README | Stack, local run, env vars, demo seed |
| Worklog | `.worklog/README.md` (under 200 lines, no personal details, example removed) |
| Agent files | `CLAUDE.md`, `AGENTS.md`, `.claude/`, `.mcp.json`, `.githooks/`, `docs/plans/`, `agent-logs/` |
| Video | Up to 3:00, screen recording plus your voiceover |
| Form fields | Name, summary, description, repo link, video link, stack (Elixir) |

**Session-log export** (`scripts/export_agent_logs.exs`):

- Copies `~/.claude/projects/*uform*/` (JSONL, including subagent transcripts, and **this planning session**) into `agent-logs/claude-code/`.
- Redacts home paths (→ `~`), emails, your real name, account and org IDs, `sk-ant-…` keys, and **all embedded images** (this session's dashboard screenshots show your name and country).
- A leak check (`scripts/check_logs_clean.sh`) runs in pre-commit and CI.

**Video outline (≤3:00):**

| Time | Section | What's on screen |
|---|---|---|
| 0:00 | Hook | The uform meaning; Alex, a frontend dev heading for Elixir backend |
| 0:15 | C1 Profile | Fill in the profile and goal |
| 0:40 | C2 Gaps | Transfer badges, add/remove, graph view |
| 1:05 | C3 Path | Pace switch, budget fit |
| 1:30 | C4 Progress | Mark done, "missed yesterday", edit goal → diff |
| 2:00 | C5 Agent | Free-text goal, transfer notes, readiness check, chaos → fallback |
| 2:40 | Extensions | Montage: deploy URL, .ics, any-domain ("underwater photography") |

## Risks → mitigations

- **Toolchain install without Homebrew** → the official installer script, with mise as the fallback. Time-boxed to 45 minutes.
- **You're new to reading Elixir** → elixir-reviewer, Credo strict, AGENTS.md usage rules, and short "what this module does" notes at the gates.
- **LLM latency on video** → async calls, skeleton loaders, cached results, and pre-warmed seed data. The video can be cut.
- **Scope creep** → the P0–P2 cut order; extensions only after Gate E.
- **Leaking personal data** → the sanitizer, the leak check, a repo-local noreply email, and a manual skim before the final push.
- **Abuse of the public deploy** → per-user data scoping (tested), per-IP rate limits, per-user and global daily token caps, guest expiry, and an optional access code for AI features.
- **iCloud SMTP rejects mail or it lands in spam** → test it on Gate F. The guest demo doesn't depend on email, so judges are never blocked.
- **Deadline** → submit by Tue evening; the morning of Wed 9 Dec is buffer only.

## Verification (end to end)

1. `mix precommit` is green locally and in CI (compile with warnings as errors, format, Credo strict, Sobelow, all tests including properties).
2. `mix uform.plan --persona alex` gives the expected order (prerequisites first) and plausible hours.
3. qa-verifier goes through C1–C5 in the browser on localhost and on the Dokploy URL, with screenshots attached at each gate.
4. Chaos run: each injected fault shows a visible fallback, and no LiveView crashes (check the logs and LiveDashboard).
5. A `@tag :live_llm` smoke test against the real API passes once (manual run).
6. `scripts/decisions.sh` shows every D1–D13 with at least one commit, and `git log --oneline -- .worklog/README.md` spans Dec 5–8.
7. The leak check over `agent-logs/` and the whole repo is clean. `wc -l .worklog/README.md` is under 200.
8. A fresh clone into a temp directory, following the README, boots the app with seeds.
9. The video is ≤3:00 and shows C1–C5 plus the failure path.

## Left to the builder

- Exact prompt wording.
- Exact token values within the chosen direction. You can steer at Gate C.
- The SVG layering heuristic.
- The specific affinity and prerequisite values, within the rules above.
- Session-splitting details.
- The Hammer limits.
- Whether transfer notes stream token by token (P1) or arrive whole (P0).
