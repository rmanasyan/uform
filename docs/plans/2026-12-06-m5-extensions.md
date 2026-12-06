# M5 Extensions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development, one task at a time, in order. Task 5 is run by the controller with the user, not by a subagent. Steps use checkbox (`- [ ]`) syntax.
>
> **First action after approval:** save this file as `docs/plans/2026-12-06-m5-extensions.md`, commit it (docs only), then start the run. The controller keeps `docs/plans/2026-12-06-m5-ledger.md` as in M3/M4.

## Context

C1–C5 are done (M4 and the D12 design revision landed on day 3, a day ahead of the PRD schedule). M5 builds the four extensions the PRD lists, which break ties between shortlisted entries and fill the video's extensions montage:
1. a server-rendered SVG graph on Gaps;
2. `.ics` and Markdown exports;
3. any-domain packs (the LLM drafts a skill map for a field outside software, the learner reviews it and makes it their goal);
4. the Dokploy deploy at `uform.mnsn.pro` with abuse guards.

What we decided while planning, with the user:
- An accepted pack **becomes the goal**, and runs through Gaps, Path, Today and Progress unchanged.
- Calendar events go **at a time the learner picks** (08:30 by default).
- **No access code.** Rate limits, the daily token cap and guest expiry guard the deploy.
- Dokploy is already installed on the VPS.

**Goal:** the four M5 extensions work end to end, ship with tests, and are live at `https://uform.mnsn.pro`, with the guest demo and a magic-link login working there (Gate F).

**Architecture:**
- **Graph:**
  - A pure, web-side layout module (`UformWeb.GraphLayout`) turns nodes and prerequisite edges into coordinates: left-to-right layers by longest path, then barycentre ordering.
  - A HEEx `skill_graph` component draws it with our tokens.
  - Gaps and the domain page both feed it, through `UformWeb.SkillGraph`.
- **Exports:**
  - Pure renderers of `%Paths.Progress{}` (`UformWeb.Exports.Ics` and `.Markdown`). They sit in the web layer because the Markdown needs `UformWeb.Format`, the same reasoning M4 used for the replan sentence.
  - A thin `ExportController` serves them, with the browser's date passed as `?today=`.
- **Packs:**
  - `Uform.Skills.Pack` is a pure Ecto embedded schema: the review form's data, its validation (at most 15 skills, acyclic, hours within the level's range) and its conversion to a `%Graph{}` and targets.
  - `Coach.draft_domain_pack/2` fills it through the existing LLM facade.
  - `Profiles.preview_pack/3` and `Profiles.adopt_pack/2` run it through `Planning.build/1` and persist it as AI custom skills plus a goal (`source: :pack`).
- **Deploy:**
  - `mix phx.gen.release --docker`, with migrations run by the server script before start.
  - iCloud SMTP via `Swoosh.Adapters.SMTP` (`gen_smtp`).
  - Hammer per-IP on `POST /demo`, behind a client-IP helper that reads the right-most `X-Forwarded-For` entry Traefik appends.
  - A per-user LLM throttle in the facade (new reason `:throttled`, which doesn't melt the circuit).
  - Dokploy provisioned through its API by the controller, with the user's secrets pasted in the Dokploy UI.

**Settled here (the PRD leaves these open or has moved on):**
- **Decision IDs:** D12 is already taken by the design revision.
  - New decisions: **D13** for the deploy and its abuse guards, **D14** for any-domain packs.
  - The graph carries **D9**, which already promises it; the exports carry **D8**, since they render the derived schedule. Each gets a clause appended to that entry's Choice line, with no new lines.
  - If the highest `### Dn.` heading isn't D12 when Task 3 starts, use the next two free IDs everywhere and say so in the report.
- **Worklog line budget:** the log is at 182 lines and must stay under 200, with M6 still to add its "Anything else" lines.
  - Task 3 makes room by flattening the bulleted Choice fields of D2, D3 and D8 into one line each, and folding the two-command code block under "Linking decisions" into one inline sentence.
  - Each new entry is exactly 12 lines.
  - Target after M5: `wc -l .worklog/README.md` ≤ 194.
- **The access code is dropped.** The PRD lists it as optional, and judges must reach the AI without one.
- **Per-user LLM throttle instead of per-IP on LiveView events.** Guests come from `POST /demo` (limited per IP), so a per-user bucket in `LLM.ask/1` covers LiveView abuse without plumbing IPs through sockets.
- **`draft_domain_pack` gets a per-request deadline of 60 s.** Medium effort at 4096 tokens won't fit the 20 s used by every other call. `Request` gains `timeout_ms` (nil means the config value).
- **Packs reuse existing tables.** Pack skills become `custom_skills` (key `"u-" <> slug(name)`, origin `:ai`, or `:user` for rows the learner added). The goal uses the model's `kind` (`:role | :project | :stack`) and a new `source: :pack`, which is the only migration. Adopting a pack doesn't carry over the old goal's user-added skills.
- **Hours map onto complexity.** `complexity = hours / band_sum(level)`, where band sums are 1: 2 h, 2: 10 h, 3: 30 h, 4: 70 h. The allowed range is complexity 0.3–1.6, so integer hours of 1–3, 3–16, 9–48 or 21–112 by level. The LLM parse clamps into that range; the review form rejects values outside it with the range in the message.
- **Edges inside a pack reference a stable row `id`, not the name**, so renaming a skill in review doesn't break what builds on it.
- **Calendar events use floating local time** (no TZID: the app has no timezone, D8).
  - Sessions on the same day run back to back from the chosen time.
  - UIDs are stable per profile and date, so re-importing a newer plan updates the events instead of duplicating them.
- **Execution is sequential on `main`**, as in M3 and M4. The tracks share `.worklog/README.md`, the router, `mix.exs`/`_build` and the test database, so they don't run as parallel sessions.

**Tech Stack:** Phoenix 1.8.17, LiveView 1.2.15 (`inputs_for` with `sort_param`/`drop_param`, `start_async`, `handle_params`), Ecto embedded schemas, StreamData, Req 0.7.5. New dependencies, all named by the PRD: `:hammer` (~> 7.0), `:gen_smtp` (~> 1.2). Releases: `mix phx.gen.release --docker`. Dokploy REST API.

**Spec:** `docs/PRD.md` (M5; the "Agent feature (C5)" table row `draft_domain_pack`; Architecture; Risks; Verification) and `docs/design.md` (tokens, colour meanings, page rules, Hallmark lint list). Also read `docs/plans/2026-12-06-m4-agent.md` (Global Constraints and the LLM call pattern), which this plan follows.

## Global Constraints

- **Shell:** prefix every shell command with `export PATH=$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH`.
- **Local services:** Postgres runs on 5434 and never 5432. A dev server runs on :4000; don't start or kill it.
- **Shared tree:** commit only the task's own paths (`git add <paths>`). If a file already has someone else's uncommitted changes, stop and ask the controller.
- **Secrets:**
  - Never read or print `.env*`, and never export `ANTHROPIC_API_KEY` in the shell.
  - Load `.env.deploy` only inside the single command that needs it (`set -a; . ./.env.deploy; set +a; curl ... -H "x-api-key: $DOKPLOY_API_KEY"`), and never echo it.
  - Once the user has pasted secrets into Dokploy, pipe every Dokploy response through `jq 'del(.. | .env?, .password?, .databasePassword?)'` before printing it.
  - Never call an endpoint that overwrites the environment (`application.saveEnvironment`) after that point.
- **Tests and LLM calls:**
  - No live LLM calls in the default run; tests use `Uform.LLM.Mock`, `script_llm/2` and `Req.Test`.
  - Every LLM call goes through `Uform.LLM.ask/1` inside `start_async(..., supervisor: Uform.TaskSupervisor)`.
- **Architecture:**
  - `lib/uform/planning/*`, `lib/uform/skills/*` and `lib/uform/coach/*` do no IO.
  - Contexts take `%Scope{}` first.
  - `UformWeb.GraphLayout`, `UformWeb.SkillGraph` and `UformWeb.Exports.*` are pure.
  - LiveViews and the controller stay thin.
- **Untrusted input:**
  - Params are untrusted: `today` goes through `LocalDate.from_param/2`, `at` through a whitelist of times, and `view` is matched as a string. Never `String.to_atom`.
  - AI text and user-typed skill names are rendered escaped in HEEx, escaped per RFC 5545 in `.ics`, and backslash-escaped in Markdown.
- **UI:**
  - Follow `docs/design.md`: tokens only (SVG uses `fill-*`/`stroke-*` utilities or `var(--color-…)`), amber for the person, cool for the instrument, no shadows or gradients, sentence case, one primary button per screen, and real buttons and links with ids and the focus ring. Check every screen at 375 px.
  - New components get a state in `/dev/styleguide`.
  - Run `/ui-review` after Tasks 2, 7, 10 and 11.
- **Copy:**
  - Buttons are verbs, and the toast repeats the verb.
  - No eyebrows, no all-caps, no `→` on buttons, no `A · B` strings.
  - Durations and dates go through `UformWeb.Format`.
- **Style:** `@moduledoc` on every module, and `@doc` plus `@spec` on public functions.
- **Commits:**
  - `mix precommit` is green before every commit.
  - Messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`, then the task's `Decision:` lines as the very last lines.
  - Pushes to `main` are pre-approved.
  - **Every Dokploy create, deploy or webhook call needs the user's go-ahead at the time** (CLAUDE.md: "Ask first: deploy changes").

## Review Focus

- **Calendar text that breaks importers:** names with `,`, `;`, `\`, newlines or emoji, and long descriptions, must be escaped and folded at 75 octets without splitting a UTF-8 character. Test: Task 6 (StreamData property).
- **Exports in edge states:** a user with no path, a finished path, or availability with no study days (`{:error, :no_study_time}`) gets a redirect with a message, or a valid calendar with zero events, and never a 500. Tests: Task 7.
- **A pack draft the model got wrong:** a loop, a self-reference, duplicate names, unknown `requires` ids, more than 15 skills, or hours far outside the range. It should be clamped or trimmed, or rejected as `:invalid_output` with the "build it by hand" fallback, never a crash or an empty, stuck page. Tests: Task 9.
- **Visitors behind the proxy:** every visitor must not share the proxy's IP in one `/demo` bucket, and a spoofed `X-Forwarded-For` prefix must not dodge the limit. Tests: Task 4.
- **Big graphs on a phone:** 30 or more nodes, or one wide layer, at 375 px. The graph scrolls sideways inside its own container, labels are truncated with the full name in `<title>`, and nodes never overlap. Tests: Task 1 (property) and Task 2.

## Tasks at a glance

| # | Priority | Task | Trailers |
|---|---|---|---|
| 1 | P1 | Graph layout core | D9 |
| 2 | P1 | Graph view on Gaps | D9 |
| 3 | P1 | Release build and production config; log D13 and trim the log | D13 |
| 4 | P1 | Abuse guards: client IP, `/demo` limit, per-user LLM throttle | D11, D13 |
| 5 | P1 | Dokploy provisioning and Gate F (controller with the user) | D13 |
| 6 | P2 | `.ics` and Markdown renderers | D8 |
| 7 | P2 | Export controller and Path's export panel | D8 |
| 8 | P2 | Pack core; log D14 | D14 |
| 9 | P2 | `draft_domain_pack` coach call | D10, D14 |
| 10 | P2 | Domain page: draft, review, preview | D14 |
| 11 | P2 | Make it my goal | D14 |

Each task leaves the app whole. If time runs short, cut from the bottom. Task 5 may wait for the user while Tasks 6–11 run; it is the controller's call.

---

### Task 1: Graph layout core (P1)

**Files:**
- Create: `lib/uform_web/graph_layout.ex` and `test/uform_web/graph_layout_test.exs`.

**Interfaces (produced):**
- **Input types:**
  - `@type node_in :: %{key: String.t(), label: String.t(), detail: String.t() | nil, tone: :goal | :gap | :known | :excluded}`
  - `@type edge_in :: {prerequisite :: String.t(), dependent :: String.t()}`
- **`UformWeb.GraphLayout.layout([node_in], [edge_in]) :: %UformWeb.GraphLayout{width: pos_integer, height: pos_integer, nodes: [placed], edges: [%{from, to, d: String.t()}]}`.**
  - `placed` is the input node plus `x`, `y`, `layer` and `title` (the full label).
  - `label` is truncated to 22 graphemes with "…".
- **Constants:**
  - `@node_w 176`, `@node_h 48`, `@col_gap 48`, `@row_gap 12`, `@pad 4`.
  - Edges are cubic Béziers from the right middle of the prerequisite to the left middle of the dependent.

- [ ] **Step 1: Write the failing tests**
  - `layout/2 puts a prerequisite in an earlier column`: SQL → Ecto → Phoenix gives layers 0, 1 and 2, with x strictly increasing.
  - `edges to unknown keys and self-loops are dropped`.
  - `layout is deterministic` (same input, same output) and `ties order by label`.
  - Properties over `Generators.dag_scenario/0`, mapped to nodes and edges:
    - every edge's `x_from + @node_w < x_to`;
    - no two node boxes overlap;
    - every node lies inside `width × height`.
  - Property: `layout terminates and places every node on arbitrary edge lists, cycles included` (the nodes left in a cycle go into one final layer).
- [ ] **Step 2: Run it to verify it fails**: `mix test test/uform_web/graph_layout_test.exs`. Expected: FAIL (module undefined).
- [ ] **Step 3: Implement `layout/2`.** Longest-path layering via Kahn's algorithm, then 4 barycentre sweeps (alternating left-to-right and right-to-left, with ties broken by label), then coordinates from the constants.
- [ ] **Step 4: Run the tests**: they pass. Then run `mix precommit`.
- [ ] **Step 5: Commit** "Lay out skill graphs in columns, prerequisites first", with the trailer `Decision: D9`.

### Task 2: Graph view on Gaps (P1)

**Files:**
- Create:
  - `lib/uform_web/skill_graph.ex`
  - `lib/uform_web/components/graph_components.ex`
  - `test/uform_web/skill_graph_test.exs`
  - `test/uform_web/live/gaps_graph_test.exs`
- Modify:
  - `lib/uform_web.ex` (import `GraphComponents` in `html_helpers`)
  - `lib/uform_web/live/gaps_live.ex`
  - `lib/uform_web/live/dev/styleguide_live.ex`
  - `docs/design.md` (a "Graph" component entry)
  - `.worklog/README.md` (a D9 Choice clause)

**Interfaces:**
- **Consumes:** `GraphLayout.layout/2` from Task 1; GapsLive's assigns (`for_goal`, `needed_first`, `met`, `skipped`, `removed`, `steps`, `names`).
- **Produces:**
  - `UformWeb.SkillGraph.from_gaps(%{for_goal, needed_first, met, skipped, removed, steps, names}) :: {[node_in], [edge_in]}`:
    - Tones: `:goal` for `for_goal`, `:gap` for `needed_first`, `:known` for `met` and `skipped`, `:excluded` for `removed`.
    - Details: `Format.duration(step.minutes)` for gaps, "known", "skipped" or "left out".
    - Edges come from each requirement's `{:prerequisite_of, k}` reasons, and from each removed skill's `needed_by`.
  - The component `<.skill_graph id layout label />` renders an `<svg role="img" aria-labelledby>` holding `<title>` and `<desc>` ("N skills in M columns, prerequisites on the left").
    - Each node is a `<g id={"#{@id}-node-#{key}"} data-tone>` with a `rect`, two `<text>` lines and a `<title>`.
    - Each edge is a `<path id={"#{@id}-edge-#{from}-#{to}"}>`.
    - The SVG is wrapped in `<div class="overflow-x-auto">` at its natural pixel size.
  - Tone styling:
    - `:goal`: `stroke-primary`.
    - `:gap`: `stroke-line-strong` on `fill-surface`.
    - `:known`: `fill-sunk`, `ink-muted` text.
    - `:excluded`: a dashed `stroke-line`, `ink-faint` text.
    - Edges: `stroke-line-strong`, no fill, no markers.

- [ ] **Step 1: Write the failing tests.**
  - `SkillGraph.from_gaps/1`: tones, details and edges for a hand-built assigns map, including a removed prerequisite.
  - LiveView, with `register_and_log_in_user` plus the existing Gaps fixtures:
    - `#gaps-view` is a `segmented` control with options list and graph.
    - Clicking graph patches to `/gaps?view=graph` and shows `#skill-graph` with `#skill-graph-node-<key>` for every gap and known skill.
    - `#skill-graph-edge-sql-postgresql` (or the fixture's real pair) is there, and `#to-learn` is gone in graph view.
    - `?view=bogus` renders the list.
    - Excluding a skill in list view and then switching shows its node with `data-tone="excluded"`.
- [ ] **Step 2: Run the tests**: they fail.
- [ ] **Step 3: Implement.**
  - Add `handle_params/3` to GapsLive, reading `"view"` (`"graph"` or anything else for list). Assign `view` and, in graph view only, `graph_layout`, recomputed in `assign_outcome`.
  - Add the `segmented` toggle (event `set_view`, then `push_patch`) under the header. "Add a skill" stays in both views.
  - Add a styleguide state with a 6-node layout.
- [ ] **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Run `/ui-review gaps`** (desktop and 375 px, both views). Fix the blocking findings and commit them separately.
- [ ] **Step 6: Commit** "Draw the goal's skills as a graph on Gaps", with the trailer `Decision: D9`. In the same commit, append to D9's Choice: "Gaps toggles to a server-drawn SVG graph laid out in Elixir (M5)."

### Task 3: Release build and production config; log D13 (P1)

**Files:**
- Generated by `mix phx.gen.release --docker`: `Dockerfile`, `.dockerignore`, `lib/uform/release.ex`, and `rel/overlays/bin/{server,migrate}` plus their `.bat` files.
- Modify:
  - `mix.exs`, `mix.lock` (add `{:gen_smtp, "~> 1.2"}`)
  - `config/runtime.exs`, `config/config.exs`, `config/test.exs`
  - `lib/uform/accounts/user_notifier.ex`
  - `README.md`, `.worklog/README.md`
- Create:
  - `docs/DEPLOY.md`
  - `test/uform/accounts/user_notifier_test.exs` (or extend the existing notifier assertions in `accounts_test.exs`)

**Interfaces (produced):**
- `config :uform, :mail_from, {"uform", address}`:
  - `config.exs` default: `{"uform", "noreply@uform.localhost"}`.
  - `runtime.exs` prod: `System.fetch_env!("MAIL_FROM")`.
- `UserNotifier` reads `Application.fetch_env!(:uform, :mail_from)`.
- Prod `runtime.exs`:
  - Raises when `PHX_HOST`, `SMTP_USERNAME`, `SMTP_PASSWORD` or `MAIL_FROM` is missing (`PHX_HOST` no longer falls back to `example.com`).
  - Configures `Swoosh.Adapters.SMTP`: relay `smtp.mail.me.com`, port 587, `tls: :always`, `auth: :always`, `ssl: false`, and `tls_options: [verify: :verify_peer, cacerts: :public_key.cacerts_get(), server_name_indication: ~c"smtp.mail.me.com", depth: 99, customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]]`.
- `rel/overlays/bin/server` runs `./migrate` before `PHX_SERVER=true exec ./uform start`.

- [ ] **Step 1: Check the worklog.** The highest heading is `### D12.` (see "Decision IDs" above). Write D13 in 12 lines.
  - Title: "Deploy as a Docker release on my VPS with Dokploy, guarded by rate limits".
  - Options: Fly.io; Gigalixir; Dokploy on my VPS.
  - Agent's role: I chose Dokploy and the domain; the agent planned the release, the SMTP and the guards; I paste the secrets.
  - In the same edit, apply the trims from "Worklog line budget" above. `wc -l` should then be ≤ 182.
- [ ] **Step 2: Write the failing test.** `deliver_login_instructions/2` sends from `Application.fetch_env!(:uform, :mail_from)`; set it in `config/test.exs` to `{"uform", "test@uform.localhost"}`.
- [ ] **Step 3: Run it**: it fails (the sender is still `contact@example.com`).
- [ ] **Step 4: Generate and configure.**
  - Run `mix help phx.gen.release`, then `mix phx.gen.release --docker`.
  - If the generator can't find a `hexpm/elixir` tag for 1.20.5 / OTP 29.1.3, look it up with `curl -s "https://hub.docker.com/v2/namespaces/hexpm/repositories/elixir/tags?name=1.20.5-erlang-29.1.3-debian&page_size=25"` and set `BUILDER_IMAGE`/`RUNNER_IMAGE` by hand.
  - Check that the Dockerfile copies `priv` before `mix compile` (the catalog is compiled from `priv/catalog`), and runs `mix compile` before `mix assets.deploy` (colocated hooks).
  - Add `.env*`, `agent-logs`, `tmp` and `.claude` to `.dockerignore`.
  - Add `gen_smtp`, the runtime config and the notifier change.
- [ ] **Step 5: Smoke-test the release locally** (there's no Docker on this machine; Dokploy builds the image).
  1. `MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release --overwrite`.
  2. `createdb -p 5434 -U postgres uform_release_smoke`.
  3. Run `_build/prod/rel/uform/bin/server` with these values passed on the command line, not exported, and with none of them real secrets: `DATABASE_URL=ecto://postgres@localhost:5434/uform_release_smoke`, a `SECRET_KEY_BASE` from `mix phx.gen.secret`, `PHX_HOST=localhost`, `PORT=4001`, dummy SMTP values and `MAIL_FROM`.
  4. Expected: migrations run, and `curl -s -o /dev/null -w '%{http_code}' localhost:4001/` gives `200`.
  5. Stop the server, drop the database, and run `mix phx.digest.clean --all` so dev doesn't serve digested assets.
- [ ] **Step 6: Write `docs/DEPLOY.md`.** It covers:
  - the env table: secret (`ANTHROPIC_API_KEY`, `SECRET_KEY_BASE`, `DATABASE_URL`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `MAIL_FROM`) or not (`PHX_HOST`, `UFORM_LLM_MODEL`, `UFORM_LLM_DAILY_TOKENS`, `UFORM_CHAOS`, `UFORM_PROXY_HOPS`, `POOL_SIZE`);
  - the DNS record (DNS only, no proxy in front, or set `UFORM_PROXY_HOPS` to the number of proxies);
  - the Dokploy steps (Task 5 fills in the exact calls);
  - the SMTP smoke test and how to roll back.
  
  Add the prod variables to README's Configuration table, with a link to DEPLOY.md.
- [ ] **Step 7: Run `mix precommit`**: green.
- [ ] **Step 8: Commit** "Build a Docker release that migrates on start and mails through iCloud", with the trailer `Decision: D13`.

### Task 4: Abuse guards (P1)

**Files:**
- Create:
  - `lib/uform/rate_limit.ex`, `lib/uform_web/client_ip.ex`
  - `test/uform_web/client_ip_test.exs`, `test/uform/llm_throttle_test.exs`
- Modify:
  - `mix.exs`, `mix.lock` (`{:hammer, "~> 7.0"}`)
  - `lib/uform/application.ex`
  - `config/config.exs`, `config/test.exs`, `config/runtime.exs`
  - `lib/uform/llm.ex`, `lib/uform/llm/error.ex`, `lib/uform_web/coach_text.ex`
  - `lib/uform_web/controllers/demo_controller.ex`, `test/uform_web/controllers/demo_controller_test.exs`
  - `.worklog/README.md` (D13 Choice clause)

**Interfaces (produced):**
- **Rate limiter:** `Uform.RateLimit` is `use Hammer, backend: :ets`, started in `application.ex` before the Endpoint. Check the Hammer 7 API with Tidewave `get_docs` after `deps.get`.
- **`UformWeb.ClientIp.get(Plug.Conn.t()) :: String.t()`:**
  - With `config :uform, :proxy_hops, n` set to n > 0, it takes the n-th entry from the right of `x-forwarded-for`.
  - Otherwise, or when the header is short or invalid, it takes `conn.remote_ip`.
  - It returns the address as a string.
  - `proxy_hops` is 0 by default and `UFORM_PROXY_HOPS` (default 1) in prod.
- **Demo limit:** `config :uform, :rate_limits, demo: {10, :timer.hours(1)}, llm: {30, :timer.minutes(10)}`.
  - Test config: `demo: {1_000, ...}`, and `llm: nil`, which turns the throttle off.
- **LLM throttle:**
  - `Uform.LLM.Error.reasons/0` gains `:throttled`. `Error.melts?/1` stays false for it.
  - `CoachText.reason(:throttled)` is "Too many AI requests. Try again in a few minutes".
  - `LLM.ask/1` checks the per-user bucket `"llm:#{user_id}"` first, only when `request.user_id` is set and the limit isn't nil. A denied call takes the existing fast-fail path, so it is logged with reason `throttled` and the circuit stays closed.

- [ ] **Step 1: Write the failing tests.**
  - `ClientIp`:
    - With 0 hops, it uses `remote_ip`.
    - With 1 hop and `"6.6.6.6, 203.0.113.7"` (a spoofed prefix, then the address Traefik appended), it gives `"203.0.113.7"`. Name the test `the right-most entry wins, so a spoofed prefix can't dodge the limit`.
    - With 2 hops and `"6.6.6.6, 203.0.113.7, 198.51.100.9"`, it gives `"203.0.113.7"`.
    - A header shorter than the hop count, or garbage, falls back to `remote_ip`.
    - IPv6 works.
  - The demo limit (`async: false`, `Application.put_env` restored `on_exit`, limit 1): a second `POST /demo` from the same `conn.remote_ip` redirects to `/` with the flash "You've started a lot of demos from here. Try again in an hour." and creates no second guest. A different `remote_ip` still gets in.
  - The LLM throttle (`async: false`, limit 1): the second `LLM.ask/1` for the same user returns `{:error, %Error{reason: :throttled}}`, writes one `llm_calls` row with `error_reason "throttled"` and doesn't melt the circuit. Another user is unaffected.
- [ ] **Step 2: Run the tests**: they fail.
- [ ] **Step 3: Implement.** Add the dependency, the limiter, the helper, the controller branch, the facade check, the reason and its copy. Add one D13 Choice clause naming the limits.
- [ ] **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Commit** "Limit demo sign-ups per visitor and AI calls per learner", with the trailers `Decision: D11` and `Decision: D13`.

### Task 5: Dokploy provisioning and Gate F (P1, controller with the user)

This task runs no subagent. Every outward call waits for the user's go-ahead at the time.

- [ ] **Step 1: Ask the user** to:
  - put `DOKPLOY_URL` and `DOKPLOY_API_KEY` in `~/Code/uform/.env.deploy`;
  - create an A record `uform.mnsn.pro` → the VPS IP (DNS only);
  - say whether Dokploy has GitHub connected (otherwise we use the public repo's git URL plus a deploy webhook).
  
  Check with `dig +short uform.mnsn.pro`.
- [ ] **Step 2: Read the Dokploy API reference** with the web-fetch agent (`docs.dokploy.com`, the API section), and write down the exact procedures for:
  - creating a project, a Postgres service and an application;
  - setting the source and the Dockerfile build type;
  - saving the environment;
  - adding a domain with Let's Encrypt;
  - deploying.
- [ ] **Step 3: With the user's go-ahead**, create:
  - the project `uform`;
  - the Postgres service, then deploy it;
  - the application: source `main`, Dockerfile build, port 4000, domain `uform.mnsn.pro` with HTTPS;
  - the non-secret env: `PHX_HOST=uform.mnsn.pro`, `UFORM_LLM_MODEL=claude-opus-5-5`, `UFORM_LLM_DAILY_TOKENS=200000`, `UFORM_CHAOS=1`, `UFORM_PROXY_HOPS=1`;
  - auto-deploy on push, through the GitHub app or a `gh api` webhook (ask before creating the webhook).
- [ ] **Step 4: The user pastes the secrets** into the Dokploy env box below the non-secret lines: `ANTHROPIC_API_KEY`, `SECRET_KEY_BASE` (they run `mix phx.gen.secret`), `DATABASE_URL` (the internal URL from the Postgres page), `SMTP_USERNAME`, `SMTP_PASSWORD` (an app-specific password) and `MAIL_FROM`. From here on, filter every response with `jq` (see Global Constraints).
- [ ] **Step 5: With the go-ahead, deploy.** Read the build log until it succeeds. Then `curl -sI https://uform.mnsn.pro` gives `200`, with HSTS.
- [ ] **Step 6: Check the deploy.**
  - qa-verifier runs on the deploy: the guest demo, C1–C5, the chaos panel, and 375 px.
  - The user sends a magic link to their own address and signs in, which is the SMTP smoke test.
- [ ] **Step 7: Finish the docs.** Write the exact procedures (no IDs, no secrets) into `docs/DEPLOY.md`. Commit "Record the Dokploy setup", with the trailer `Decision: D13`, and push. The push itself redeploys, which proves auto-deploy works.

### Task 6: `.ics` and Markdown renderers (P2)

**Files:**
- Create:
  - `lib/uform_web/exports/ics.ex`, `lib/uform_web/exports/markdown.ex`
  - `test/uform_web/exports/ics_test.exs`, `test/uform_web/exports/markdown_test.exs`

**Interfaces (produced):**
- **`UformWeb.Exports.Ics.from_progress(Paths.Progress.t(), keyword()) :: String.t()`:**
  - Options: `start: Time.t()` (default `~T[08:30:00]`), `stamp: DateTime.t()`, `url: String.t()` (the `/today` URL).
  - It reads `PlanText.selected_schedule/1`'s sessions (`%{date, step_key, minutes}`), with names from `progress.path.steps` (by `skill_key`).
  - Calendar headers: `VERSION:2.0`, `PRODID:-//uform//plan//EN`, `CALSCALE:GREGORIAN`, `METHOD:PUBLISH`, `X-WR-CALNAME:uform`.
  - Each session becomes one `VEVENT`:
    - `UID:uform-<profile_id>-<yyyymmdd>-<n>@uform.mnsn.pro`, where n is the session's index on that day;
    - `DTSTAMP` in UTC (`Z`);
    - floating `DTSTART`/`DTEND`, with sessions on the same day back to back from `start`;
    - `SUMMARY:<name> (uform)`;
    - `DESCRIPTION`: "<minutes> min on <name>. Open <url>".
  - No schedule (`nil`) gives a calendar with zero events.
  - Lines end with CRLF. Text escapes `\\`, `\;`, `\,` and `\n`. Lines are folded at 75 octets on UTF-8 boundaries.
- **`UformWeb.Exports.Markdown.from_progress(Paths.Progress.t(), Date.t()) :: String.t()`** writes:
  - `# <goal title>`;
  - a summary line: version, pace, time left (`Format.duration`) and finish date (`Format.date`), plus the deadline when one is set;
  - a `## Steps` checklist in path order:
    - `- [x]` for done steps, with the done date;
    - `- [x] ~~Name~~ skipped` for skipped steps;
    - `- [ ] Name, from <level> to <level>, <duration>` for pending steps, plus the transfer phrase when there is a discount.
  
  Names are Markdown-escaped (`\ * _ [ ] # < > `` ` ``).

- [ ] **Step 1: Write the failing tests.**
  - Unit tests on a hand-built `%Progress{}`:
    - the event count equals the session count;
    - a 20-minute session at the default start gives `DTSTART:20261208T083000` and `DTEND:20261208T085000`;
    - two sessions on one day run back to back;
    - UIDs are stable across two calls;
    - a nil schedule gives zero `BEGIN:VEVENT`.
  - Property: for any string name (`StreamData.string(:printable)`), every rendered line is ≤ 75 octets and valid UTF-8, and unfolding plus unescaping gives the name back.
  - Markdown:
    - the heading, the summary, and one line per step state;
    - a name `*Rust* [beta]` comes out escaped.
- [ ] **Step 2: Run the tests**: they fail. **Step 3: Implement.** **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Commit** "Render the plan as a calendar and as Markdown", with the trailer `Decision: D8`.

### Task 7: Export controller and Path's export panel (P2)

**Files:**
- Create: `lib/uform_web/controllers/export_controller.ex`, `test/uform_web/controllers/export_controller_test.exs`.
- Modify:
  - `lib/uform_web/router.ex` (the authenticated controller scope, next to `post "/users/update-password"`)
  - `lib/uform_web/live/path_live.ex`, `test/uform_web/live/path_live_test.exs`
  - `.worklog/README.md` (a D8 Choice clause)

**Interfaces:**
- **Consumes:** Task 6's renderers, `Paths.progress/2` and `LocalDate.from_param/2`.
- **Routes:** `get "/path/export.ics", ExportController, :calendar` and `get "/path/export.md", ExportController, :markdown`.
- **Params:**
  - `today` goes through `LocalDate.from_param(params["today"], Date.utc_today())`.
  - `at` must be one of `ExportController.times/0`: "06:00" to "21:30" every 30 minutes. Anything else gives "08:30".
- **Responses:**
  - `send_download(conn, {:binary, body}, filename: "uform-plan.ics", content_type: "text/calendar", charset: "utf-8")`, and likewise `uform-plan.md` as `text/markdown`.
  - `{:error, :no_profile | :no_goal | :no_path}` redirects to `/path` with the flash "Build your path first".
- **Path page:**
  - An "Export" section at the bottom, `id="export"`.
  - A GET `<.form>` `id="export-calendar"` with `<.input type="select" name="at">` (default 08:30), a hidden `today` input with `data-local-date`, and a secondary button "Add to calendar".
  - A link `id="export-markdown"` "Download as Markdown", with `?today=#{@today}`.

- [ ] **Step 1: Write the failing tests.**
  - The controller, with `register_and_log_in_user` and a generated path:
    - `.ics` gives 200, `text/calendar`, a `content-disposition` attachment, `BEGIN:VCALENDAR`, and one `VEVENT` per scheduled session;
    - `at=19:00` gives `T190000`;
    - `at=25:99` gives `T083000`;
    - `.md` gives `text/markdown` and starts with `# `;
    - with no path, it redirects to `/path` with the flash;
    - a logged-out request redirects to log-in;
    - a profile with no study days gives a calendar with zero events, not a 500.
  - LiveView:
    - `#export-calendar` has a `select[name=at]` with `08:30` selected;
    - `#export-markdown`'s href carries `today=` and the connect-param date.
- [ ] **Step 2: Run the tests**: they fail. **Step 3: Implement.** **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Run `/ui-review path`.** Fix the blocking findings.
- [ ] **Step 6: Commit** "Export the plan to a calendar or Markdown from Path", with the trailer `Decision: D8`. In the same commit, append to D8's Choice: "exports render the same derived schedule (.ics at a chosen local time, Markdown)."

### Task 8: Pack core; log D14 (P2)

**Files:**
- Create:
  - `lib/uform/skills/pack.ex`, `lib/uform/skills/pack/skill.ex`
  - `test/uform/skills/pack_test.exs`
  - a `pack_scenario/0` generator in `test/support/generators.ex`
- Modify: `.worklog/README.md`.

**Interfaces (produced):**
- **`%Uform.Skills.Pack{}`** (an embedded schema): `topic`, `title`, `kind` (`Ecto.Enum [:role, :project, :stack]`, default `:project`), and `embeds_many :skills, Pack.Skill, on_replace: :delete`.
- **`%Pack.Skill{}`:** `id` (a stable row id string), `name`, `level` (1..4, default 2), `hours` (integer), `requires` (`{:array, :string}` of ids) and `origin` (`Ecto.Enum [:ai, :user]`, default `:user`).
- **`Pack.changeset(pack, attrs) :: Ecto.Changeset.t()`:**
  - `cast_embed(:skills, sort_param: :skills_sort, drop_param: :skills_drop)`.
  - Between 1 and `@max_skills 15` skills, and topic ≤ 120 characters.
  - Names are required, ≤ 60 characters, and unique by `Catalog.slug/1`. The error goes on the duplicate row ("already in this map").
  - `hours` stays inside the level's range (message "between 3 and 16 hours for working level"), and `requires` ids that aren't in the pack are dropped.
  - A cycle adds an error on `:skills` naming the skills ("These skills build on each other in a loop: A, B").
- **Other functions:**
  - `Pack.max_skills/0`.
  - `Pack.hours_range(level) :: Range.t()`: 1..3, 3..16, 9..48 and 21..112.
  - `Pack.complexity(hours, level) :: float`: clamped to 0.3..1.6 and rounded to 2 places.
  - `Pack.key(skill) :: String.t()`: `"u-" <> Catalog.slug(name)`.
  - `Pack.to_graph(pack) :: Graph.t()`, via `Graph.from_parts/3`. Each edge's `min_level` is the required skill's own `level`.
  - `Pack.targets(pack) :: [Target.t()]`: every skill at its level, importance `:core`, origin `:ai`. That includes rows the learner added: an `:ai` goal skill never carries over as learner-added when the goal changes later.
  - `Pack.blank(topic) :: t()`: one empty row, for building by hand.

- [ ] **Step 1: Log D14 in 12 lines.**
  - Title: "Let the AI draft a skill map for any field, checked by code and reviewed by the learner".
  - Options: hand-curated packs; LLM-only output used directly; an LLM draft validated (size, acyclic, hours range) and edited before it joins the planner.
  - Agent's role: I picked "make it my goal" over preview-only; the agent designed the schema, the validation and the hours→complexity mapping.
- [ ] **Step 2: Write the failing tests.**
  - The changeset: a valid 3-skill pack; 16 skills is invalid; a duplicate name is invalid; hours of 40 at level 2 are invalid with the range message; a loop A→B→A is invalid with both names; an unknown `requires` id is dropped.
  - Dropping a row through `skills_drop` removes it from the others' `requires`.
  - `complexity(10, 2) == 1.0` and `complexity(100, 2) == 1.6`.
  - Properties over `pack_scenario/0` (n ≤ 15, acyclic id edges):
    - the changeset is valid;
    - `to_graph/1` is `Graph.acyclic?`;
    - every complexity is within 0.3..1.6;
    - `Planning.build/1` with zero levels puts every prerequisite before its dependent.
  - Property: adding one back edge always makes the changeset invalid.
- [ ] **Step 3: Run the tests**: they fail. **Step 4: Implement.** **Step 5: Run the tests and `mix precommit`**: green.
- [ ] **Step 6: Commit** "Model a drafted skill map as a checked pack the planner can run", with the trailer `Decision: D14`.

### Task 9: `draft_domain_pack` coach call (P2)

**Files:**
- Create:
  - `lib/uform/coach/domain_draft.ex`
  - `priv/llm_fixtures/draft_domain_pack.json` (hand-written, "underwater photography", 8–10 skills)
  - `test/uform/coach/domain_draft_test.exs`, `test/uform/coach/draft_domain_pack_test.exs`
- Modify:
  - `lib/uform/llm/request.ex` (the kind and `timeout_ms`)
  - `lib/uform/llm.ex` (`request.timeout_ms || config(:timeout_ms)`)
  - `lib/uform/llm/anthropic.ex` (`receive_timeout` from the request when set)
  - `lib/uform/coach/prompts.ex`, `lib/uform/coach/requests.ex`, `lib/uform/coach.ex`, `lib/uform/coach/samples.ex`
  - `test/uform/coach/samples_test.exs` (`@limits`)
  - `test/uform/llm_test.exs`, `test/uform/llm/anthropic_test.exs`

**Interfaces:**
- **Consumes:** `Pack`, `Pack.changeset/2` and `Pack.blank/1` from Task 8.
- **Produces:**
  - `Request` gains the kind `:draft_domain_pack` in `@kinds` and `@type kind`, and a `timeout_ms: pos_integer() | nil` field (default nil).
  - `Uform.Coach.DomainDraft.json_schema() :: map()`:
    - `{title, kind: enum role/project/stack, skills: [{id, name, level, hours, requires: [id], why}]}`, built with `Schema.object/1`;
    - no field named `key` or `from`, so the facade's off-catalog mapping doesn't apply.
  - `DomainDraft.parse(json, topic) :: {:ok, Pack.t()} | {:error, Ecto.Changeset.t()}`:
    - clamps first: takes 15 skills, slugs and dedupes ids, clamps levels to 1..4 and hours into `Pack.hours_range/1`, and drops self or unknown `requires`;
    - then applies `Pack.changeset/2`, so a loop comes back as an error, which the facade reports as `:invalid_output`;
    - every skill gets `origin: :ai`.
  - `Requests.draft_domain_pack(topic)` sets `max_tokens: 4096`, `effort: :medium` and `timeout_ms: 60_000`. `Coach.ask/2` stamps `user_id`, as it does for every other call.
  - `Prompts.draft_domain_pack(topic)`:
    - the system text asks for a learning map of one field with at most 15 skills, prerequisites only among the listed ids, and beginner hours to reach each level, with the level meanings 1 aware, 2 working, 3 proficient and 4 expert;
    - the user text goes through the existing `strip_angles` wrapping.
  - `Coach.check_topic(text) :: {:ok, String.t()} | {:error, :blank | :too_long}` (120 characters), and `Coach.draft_domain_pack(Scope.t(), String.t()) :: Result.t()`:
    - `:ai` with the Pack on success;
    - otherwise `:fallback` with `Pack.blank(topic)` and the error's reason;
    - it never raises.
  - `Samples.all/1` gains the kind.

- [ ] **Step 1: Write the failing tests.**
  - `DomainDraft.parse/2` takes 17 skills down to 15; a self-loop is dropped; an unknown `requires` is dropped; hours of 400 at level 2 become 16; a 2-cycle gives `{:error, changeset}`.
  - The JSON schema has `additionalProperties: false` on every object.
  - Facade: a request with `timeout_ms: 50` times out on its own deadline, even though config says 500. The mock blocks on `receive`.
  - Anthropic: `"effort" => "medium"` goes into `output_config`, and `receive_timeout` follows `timeout_ms`.
  - Coach, with `script_llm`:
    - the fixture comes back as `:ai` with 8–10 skills;
    - `error(:timeout)` gives `:fallback` with `Pack.blank/1` and the reason `:timeout`;
    - a cyclic answer gives `:fallback` with the reason `:invalid_output`;
    - `check_topic("  ")` gives `{:error, :blank}`.
- [ ] **Step 2: Run the tests**: they fail. **Step 3: Implement.** **Step 4: Run the tests and `mix precommit`**: green. `SamplesTest` passes with the new `@limits` entry.
- [ ] **Step 5: Commit** "Ask the coach to draft a skill map for a new field", with the trailers `Decision: D10` and `Decision: D14`.
- [ ] **Step 6 (controller, optional, live call):** run `mix uform.llm.record --only draft_domain_pack` once, and add the kind to `@required` in `samples_test.exs` if the recording validates. Log the live latency in the ledger, to check the 60 s choice.

### Task 10: Domain page: draft, review, preview (P2)

**Files:**
- Create: `lib/uform_web/live/domain_live.ex`, `test/uform_web/live/domain_live_test.exs`.
- Modify:
  - `lib/uform_web/router.ex` (`live "/domain", DomainLive, :index`, in the `:require_authenticated_user` live_session, because the page reads and writes the learner's profile)
  - `lib/uform/profiles.ex` (`preview_pack/3`)
  - `lib/uform_web/skill_graph.ex` (`from_pack/1`)
  - `test/uform/profiles_test.exs`
  - `docs/design.md` (add `/domain` to Hallmark's app-screen list)

**Interfaces:**
- **Consumes:** `Coach.check_topic/1` and `Coach.draft_domain_pack/2` (Task 9); `Pack` (Task 8); `<.skill_graph>` and `GraphLayout` (Tasks 1–2).
- **Produces:**
  - `Profiles.preview_pack(Scope.t(), Pack.t(), Date.t()) :: {:ok, Planning.Outcome.t()} | {:error, :no_profile | {:cycle, [String.t()]}}`. It calls `Planning.build/1` with:
    - `graph: Pack.to_graph(pack)`;
    - `levels: %{}`;
    - the profile's `experience_years` and `Availability`;
    - `targets: Pack.targets(pack)`, `excluded: MapSet.new()` and `from: today`.
  - `SkillGraph.from_pack(Pack.t()) :: {[node_in], [edge_in]}`: tone `:goal` for skills nothing builds on, `:gap` for the rest; detail = the planner's hours.
- **DomainLive ids:**
  - `#topic-form`, with the text input `topic` and the primary button "Draft a skill map";
  - `#draft-loading` (a skeleton, with the copy "Drafting takes up to a minute") and `#draft-badge` (`ai_badge`, fallback label "Build it by hand");
  - `#pack-form` (`phx-change="validate"`), with one `#pack-skill-<index>` row per skill: name, level select with `Format.level_name/1` labels, hours, a read-only "Builds on" list, and a remove control (the `skills_drop[]` checkbox styled as a button);
  - `#add-pack-skill` (a `skills_sort[]` "new" button);
  - `#pack-preview`, with `<.skill_graph id="pack-graph">`, the total hours, the finish date at the profile's pace (`PlanText.selected_schedule`-style), and the ordered step names;
  - `#pack-errors`.
  - With no profile, an empty state links to `/profile`.

- [ ] **Step 1: Write the failing tests.**
  - `preview_pack/3` returns an outcome whose steps follow the pack's prerequisites.
  - LiveView:
    - submitting `#topic-form` with "underwater photography" shows `[data-status=loading]`; `send(pid, :go)` plus `render_async` then shows `[data-status=ai]` and the fixture's rows;
    - `#pack-preview` shows a finish date and `#pack-graph-node-u-buoyancy-control` (or the fixture's real key);
    - removing a row updates the preview;
    - renaming one row to another's name shows "already in this map";
    - a blank topic shows the inline error, and no call is made;
    - `error(:timeout)` shows "AI took too long" and one blank row to build by hand;
    - pressing "Draft" twice makes one call.
- [ ] **Step 2: Run the tests**: they fail. **Step 3: Implement.** Follow ProfileLive's `start_async(:draft, ...)` and `handle_async` pattern; the `{:exit, _}` clause shows the fallback. **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Run `/ui-review domain`** (desktop and 375 px: loading, AI, fallback and validation-error states). Fix the blocking findings.
- [ ] **Step 6: Commit** "Draft, review and preview a skill map for another field", with the trailer `Decision: D14`.

### Task 11: Make it my goal (P2)

**Files:**
- Create:
  - `priv/repo/migrations/<ts>_allow_pack_goals.exs` (run `mix ecto.gen.migration allow_pack_goals`)
  - `test/uform/profiles_pack_test.exs`
- Modify:
  - `lib/uform/profiles/goal.ex` (`source` gains `:pack`)
  - `lib/uform/profiles.ex` (`adopt_pack/2`; `insert_goal` gains a `carry?` argument)
  - `lib/uform_web/live/domain_live.ex`
  - `lib/uform_web/live/profile_live.ex` (an entry link)
  - `test/uform_web/live/domain_live_test.exs`
  - `test/uform/isolation_test.exs`

**Interfaces:**
- **Consumes:** Tasks 8–10, plus `Paths.generate/2`.
- **Produces:**
  - The migration drops and recreates the `:source_valid` check on `goals` as `source IN ('template', 'ai', 'keywords', 'pack')`. It is reversible.
  - `Profiles.adopt_pack(Scope.t(), Pack.t()) :: {:ok, Goal.t()} | {:error, :no_profile | Ecto.Changeset.t()}`. It re-runs `Pack.changeset/2`, then in one transaction:
    - upserts each skill as a `CustomSkill`: origin from the row, complexity from `Pack.complexity/2`, prerequisites `[%{key: Pack.key(req), min_level: req.level}]`, validated against `Graph.put_skills(graph(scope), pack skills…)`, with `on_conflict: {:replace, [:name, :complexity, :prerequisites, :origin, :updated_at]}` and `conflict_target: [:user_id, :key]`;
    - inserts the goal with `kind: pack.kind`, `title: pack.title`, `source: :pack` and `targets: Pack.targets/1`, without carrying over the old goal's user-added skills. This runs inside the same transaction, after the upserts, so `graph(scope)` already sees the pack's skills;
    - broadcasts once.
- **UI:**
  - DomainLive gains the primary button `#adopt-pack` "Make it my goal". It calls `adopt_pack`, then `Paths.generate(scope, @today)`, then `push_navigate(to: ~p"/path")` with the flash "Made it your goal".
  - The topic button turns secondary once a pack exists, so the page keeps one primary button.
  - ProfileLive's goal step gains a link `#plan-another-field` → `/domain`.

- [ ] **Step 1: Write the failing tests.**
  - `adopt_pack/2`:
    - creates the custom skills with origin `:ai` and the edges;
    - makes the goal `source: :pack` and active;
    - doesn't carry the old goal's user-added skill;
    - a second adopt with the same names updates instead of failing;
    - an invalid pack returns a changeset and writes nothing.
  - Isolation: user B's custom skills and goal are untouched by user A's adopt.
  - LiveView: draft (fixture), then `#adopt-pack`, lands on `/path` with the pack's first step, and Progress lists a new version.
  - ProfileLive shows `#plan-another-field`, and renders an active `:pack` goal's title without selecting a template.
- [ ] **Step 2: Run the tests**: they fail. **Step 3: Implement.** Grep for every `source` match (`profile_live.ex:426` and `keyword_source/1`) and make `:pack` safe. **Step 4: Run the tests and `mix precommit`**: green.
- [ ] **Step 5: Run `/ui-review domain profile`.** Fix the blocking findings.
- [ ] **Step 6: Commit** "Make a reviewed skill map the learner's goal", with the trailer `Decision: D14`.

---

## Gate F (after Task 11, or once Task 5 is done if that is later)

Run `/gate M5`. It runs:
- `mix precommit`;
- `elixir-reviewer` on the whole M5 range;
- qa-verifier locally and on `https://uform.mnsn.pro`: the graph toggle, both exports (opening the `.ics` in a calendar app is the user's check), and a domain pack drafted and adopted on a fresh guest;
- ui-reviewer on `/gaps?view=graph`, `/path`, `/domain` and `/profile`;
- `scripts/decisions.sh` to sync commit refs, and `wc -l .worklog/README.md` ≤ 194.

Post the summary with screenshots, then carry on to M6 (gates don't block).

## Verification (end to end)

1. `mix precommit` is green locally and in CI.
2. `/gaps?view=graph` draws Alex's goal as a left-to-right graph at desktop width, and scrolls sideways at 375 px.
3. From Path, "Add to calendar" at 07:00 downloads a calendar that a calendar app opens with sessions at 07:00 on the study days. "Download as Markdown" opens as a checklist.
4. On a fresh guest: `/domain`, "underwater photography" → review → "Make it my goal" → Path and Today show the pack's steps. With chaos on (timeout), the badge shows the fallback and a row to build by hand.
5. `https://uform.mnsn.pro`: "Try the demo" works; the magic link arrives from iCloud; an 11th demo from one IP within an hour gets the friendly refusal; a burst of AI calls from one guest ends in a `throttled` badge, never a crash.
6. `scripts/decisions.sh` lists commits for D13 and D14, and the worklog has fewer than 200 lines.
