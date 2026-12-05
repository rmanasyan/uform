# M1 Planning Core Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development, one task at a time, in order. Later tasks depend on the interfaces of earlier ones. Steps use checkbox (`- [ ]`) syntax.

**Goal:** a pure, property-tested Elixir core that turns skills, a goal and availability into gaps, an ordered path with estimates, a session schedule and replan diffs, plus a `mix uform.plan` task to inspect the result.

**Architecture:**
- Curriculum data lives in versioned files under `priv/catalog/dev/`. The kit's `skills.json` stays verbatim, and the rest are `.exs` files. `Uform.Skills.Catalog` compiles these files into structs at compile time.
- `Uform.Skills.Graph` is a pure lookup struct.
- `Uform.Planning.*` modules are pure functions over plain structs: no Repo, no IO, no processes.

**Tech Stack:** Elixir 1.20, ExUnit with doctests, StreamData 1.4, Jason (to read the kit JSON at compile time).

**Spec:** `docs/PRD.md`: Domain rules, C2–C4, and the planned decisions D4–D6.

## Global Constraints

- **Purity:** no `Repo`, `File` or process calls in `lib/uform/planning/`. File IO happens only at compile time, in `Catalog`.
- **Documentation:** every public function has `@doc` and `@spec`. Every module has a `@moduledoc`. Structs use `@enforce_keys` for required fields.
- **Keys:** skill keys are lowercase slug strings, for example `"reactjs"`, `"rest-api"`, `"csharp"`, `"cpp"`, `"dotnet"`, `"dotnet-core"`.
  - Never create atoms from data.
  - Levels are integers 0–4.
  - Durations are integer **minutes**.
- **Fixed numbers from the PRD:**
  - Hours per level band (0→1, 1→2, 2→3, 3→4): `2, 8, 20, 40`.
  - Transfer discount cap: `0.6`.
  - Skip threshold: `30` minutes.
  - Experience factor: `1.2` below 1 year, `1.0` for 1–3 years, `0.9` for 3–7 years, `0.85` above 7 years.
  - Pace multipliers: Sprint `1.5`, Steady `1.0`, Gentle `0.6`.
  - LLM adjustments are clamped to ±30% (enforced in M4, not here).
- **Commits:**
  - Every commit carrying a decision ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`, followed by `Decision: Dn` line(s) as the very last lines.
  - Prefix shell commands with `export PATH=$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH`.
  - Postgres runs on port 5434 (already configured).
  - `mix precommit` must be green before each commit. Never read `.env*` files.

## Review Focus

- **No study time:** a profile with no study days, or 0 weekly minutes. `Scheduler.schedule/3` returns `{:error, :no_study_time}` instead of looping forever. Test this in Task 5.
- **Excluded prerequisite:** the user excludes a skill that other gaps need. It doesn't appear as a gap; it is listed in `assumed` together with the skills that needed it, and the planner treats it as known. Test this in Task 3.
- **Goal already met:** every target is already at its level. The result is no steps, a total of 0 and a `finish_on` of `nil`, and nothing crashes. Test this in Tasks 4 and 5.
- **Cycle in custom data:** a graph with a cycle (possible later through user or AI packs). The planner returns `{:error, {:cycle, keys}}` instead of hanging. Test this in Task 4.
- **Replan after progress:** done steps keep their order at the front, and a reordering shows only the steps that actually moved. Test this in Task 5.

---

### Task 1: Catalog data and structs (D4)

**Files:**
- Create:
  - `lib/uform/skills/skill.ex`, `prerequisite.ex`, `affinity.ex`, `goal_template.ex`, `catalog.ex`
  - `lib/uform/planning/target.ex`
  - `priv/catalog/dev/extensions.exs`, `complexity.exs`, `prerequisites.exs`, `affinities.exs`, `goals.exs`
- Test: `test/uform/skills/catalog_test.exs`
- Modify: `.worklog/README.md`, to add the D4 entry given at the end of this plan.

**Interfaces (produced):**
- `%Uform.Skills.Skill{key: String.t(), name: String.t(), category: String.t() | nil, complexity: float() (default 1.0), origin: :kit | :added, kit_id: integer() | nil}`. The required keys are `:key` and `:name`.
- `%Uform.Skills.Prerequisite{skill: key, requires: key, min_level: 1..4}`
- `%Uform.Skills.Affinity{from: key, to: key, factor: float(), note: String.t()}`, with `0 < factor <= 0.6`.
- `%Uform.Planning.Target{key: key, level: 1..4, importance: :core | :recommended, origin: :template | :ai | :keywords | :user}`
- `%Uform.Skills.GoalTemplate{key: String.t(), kind: :role | :project | :stack, title: String.t(), targets: [Target.t()]}`
- `%Uform.Skills.Catalog{skills: %{key => Skill.t()}, prerequisites: [Prerequisite.t()], affinities: [Affinity.t()], goal_templates: [GoalTemplate.t()]}`
- `Catalog.dev() :: Catalog.t()`. It is built at compile time from `priv/catalog/dev/*`, with `@external_resource` on each file. It raises `ArgumentError` at compile time if any prerequisite, affinity, goal or category key is unknown.
- `Catalog.slug(name :: String.t()) :: String.t()`. Special cases first: `"C#"` → `"csharp"`, `"C++"` → `"cpp"`, `".NET"` → `"dotnet"`, `".NET Core"` → `"dotnet-core"`. Then downcase, delete `.`, replace runs of other non-alphanumerics with `-`, and trim `-`.
- `Catalog.goal_template(Catalog.t(), key) :: {:ok, GoalTemplate.t()} | :error`

**Data:** the values are the builder's call, within these rules.
- **Kit skills:** all 100 from `skills.json`. `category` is the slug of the `parent_id` skill, or `nil`. `kit_id` is the kit's `id`.
- **`extensions.exs`:** a list of maps with an explicit `:key`, `:name`, `:category` and `:complexity`. At least these skills:
  - `elixir` (complexity 1.1)
  - `functional-programming`
  - `phoenix` (category `elixir`)
  - `liveview` ("Phoenix LiveView", category `phoenix`)
  - `ecto`
  - `otp` (1.3)
  - `exunit`
  - `rust` (1.6)
  - `cargo` (category `rust`)
  - `tokio` (category `rust`)
- **`complexity.exs`:** a map from kit key to factor, between 0.3 and 1.6. Examples: `json` 0.3, `html` 0.5, `git` 0.6, `css` 0.7, `kubernetes` 1.4, `machine-learning` 1.5. The default is 1.0.
- **`prerequisites.exs`:** `{skill, requires, min_level}` tuples. About 50 sensible edges, which must include:
  - `{"typescript", "javascript", 2}`
  - `{"nextjs", "reactjs", 2}`
  - `{"kubernetes", "docker", 2}`
  - `{"postgresql", "sql", 2}`
  - `{"phoenix", "elixir", 2}`
  - `{"liveview", "phoenix", 2}`
  - `{"ecto", "elixir", 2}` and `{"ecto", "sql", 2}`
  - `{"otp", "elixir", 2}`
  - `{"exunit", "elixir", 1}`
  - `{"elixir", "functional-programming", 1}`
  - `{"tokio", "rust", 2}`
- **`affinities.exs`:** `{from, to, factor, note}` tuples. About 35 entries, each with a one-sentence note on what carries over, because the M4 fallbacks reuse these notes. They must include:
  - `{"reactjs", "liveview", 0.35, _}`
  - `{"jest", "exunit", 0.45, _}`
  - `{"javascript", "functional-programming", 0.35, _}`
  - `{"nextjs", "phoenix", 0.3, _}`
  - `{"sql", "ecto", 0.3, _}`
  - `{"typescript", "rust", 0.2, _}`
- **`goals.exs`:** a list of maps `%{key, kind, title, targets: [{key, level, importance}]}`, with about 8 roles, 4 projects and 6 stacks (see the PRD). It must include `"elixir-backend-developer"` (role) with these targets:
  - core: elixir 3, phoenix 3, ecto 3, otp 2, exunit 2, postgresql 3, rest-api 3, git 3
  - recommended: liveview 2, docker 2, linux 2, github-actions 2

**Steps:**
- [ ] Write `catalog_test.exs` with these tests:
  - `"includes all 100 kit skills with unique slugs"`
  - `"slug handles special names"`: C#, C++, .NET, .NET Core, React.js and REST API.
  - `"kit categories come from parent_id"`: React.js → `"javascript"`.
  - `"extension skills are marked as added"`
  - `"every reference resolves"`: prerequisites, affinities, goal targets and categories.
  - `"affinity factors are in (0, 0.6]"`
  - `"goal targets use levels 1..4"`
  - `"elixir-backend-developer template has the PRD targets"`
- [ ] `mix test test/uform/skills/catalog_test.exs` fails (modules don't exist yet).
- [ ] Implement the structs, the data files and `Catalog`.
- [ ] The test passes, and `mix precommit` is green.
- [ ] Add D4 to the work log, then commit "Add skill catalog data compiled into structs", with the `Decision: D4` trailer.

### Task 2: Graph (D4)

**Files:** create `lib/uform/skills/graph.ex`; test in `test/uform/skills/graph_test.exs`.

**Interfaces:**
- **Consumes:** `Catalog.t()`.
- **Produces:**
  - `%Uform.Skills.Graph{skills: %{key => Skill.t()}, requires: %{key => [{key, min_level}]}, affinities: %{to_key => [Affinity.t()]}}`
  - `Graph.new(Catalog.t()) :: Graph.t()`
  - `Graph.from_parts([Skill.t()], [Prerequisite.t()], [Affinity.t()]) :: Graph.t()`, used by tests and property generators.
  - `Graph.skill(Graph.t(), key) :: {:ok, Skill.t()} | :error`
  - `Graph.requires(Graph.t(), key) :: [{key, 1..4}]`, which returns `[]` when there are none.
  - `Graph.affinities_to(Graph.t(), key) :: [Affinity.t()]`
  - `Graph.acyclic?(Graph.t()) :: boolean()`

**Steps:**
- [ ] Write tests:
  - `"requires/2 lists direct prerequisites with min levels"` (`liveview` → `[{"phoenix", 2}]`).
  - `"affinities_to/2 lists transfers into a skill"`.
  - `"the dev catalog graph is acyclic"`.
  - `"acyclic?/1 detects a cycle"` (a three-node cycle built with `from_parts`).
- [ ] Watch them fail, implement, watch them pass, and run `mix precommit`.
- [ ] Commit "Add pure skill graph", with the `Decision: D4` trailer.

### Task 3: Gap analysis and estimator (D5)

**Files:**
- Create `lib/uform/planning/requirement.ex`, `gap_analysis.ex`, `estimate.ex`, `estimator.ex`.
- Tests: `test/uform/planning/gap_analysis_test.exs` and `estimator_test.exs`.
- Modify `.worklog/README.md` to add D5.

**Interfaces:**
- `%Requirement{key, current: 0..4, target: 1..4, importance: :core | :recommended, reasons: [:goal | {:prerequisite_of, key}]}`
- `GapAnalysis.analyze(Graph.t(), levels :: %{key => 0..4}, [Target.t()], excluded :: MapSet.t(key)) :: %GapAnalysis{gaps: [Requirement.t()], met: [Requirement.t()], assumed: [%{key: key, needed_by: [key]}]}`
  - Targets that aren't excluded are required at their level, with the reason `:goal`.
  - The prerequisite closure is transitive. Each prerequisite is required at the highest `min_level` asked for, and gets the reason `{:prerequisite_of, k}`.
  - Each prerequisite inherits the strongest importance (`:core` beats `:recommended`) of anything that needs it.
  - An excluded prerequisite is never required; it goes into `assumed`.
  - `gaps` holds the requirements where current < target, and `met` the rest. Both are sorted by key.
- `%Estimate{minutes: non_neg_integer, base_minutes: non_neg_integer, discount: float, transfer_from: key | nil, transfer_note: String.t() | nil, experience_factor: float, skip?: boolean}`
- `Estimator.estimate(Requirement.t(), Graph.t(), levels, experience_years :: number) :: Estimate.t()`
  - `base` = the sum of band hours from `current` to `target` × 60 × complexity.
  - `discount` = the highest `factor × known_level / 4` over affinities into the skill, capped at 0.6.
  - `minutes` = `round(base × (1 − discount) × experience_factor)`.
  - `skip?` = `minutes < 30`.

**Steps:**
- [ ] Write `estimator_test.exs`. Use a tiny `Graph.from_parts` graph: a skill `"b"` with complexity 1.0, and an affinity `"a"` → `"b"` with factor 0.4.
  - `"applies bands, transfer and experience"`: from 0 to 2, with `a` at level 4 and 6 years, gives `minutes == 324` (600 × 0.6 × 0.9), `discount == 0.4`, `transfer_from == "a"`.
  - `"caps the discount at 0.6"`.
  - `"no transfer when the source skill is unknown"`.
  - `"flags steps under 30 minutes as skipped"`.
  - `"experience factor table"`: the values at 0.5, 2, 5 and 10 years.
- [ ] Write `gap_analysis_test.exs`:
  - `"goal skills below target are gaps with :goal reason"`.
  - `"prerequisites are pulled in transitively with the highest min level"`.
  - `"prerequisites inherit core importance"`.
  - `"skills at or above target are met"`.
  - `"excluded prerequisite is assumed, not a gap"`.
  - `"goal already met returns no gaps"`.
  - With `Catalog.dev()` and Alex's levels (copy them from the Task 6 persona), `"alex needs sql 1→2 as a prerequisite of postgresql and ecto"`.
- [ ] Watch them fail, implement, watch them pass, and run `mix precommit`.
- [ ] Add D5 to the work log, then commit "Add gap analysis and transparent estimator", with the `Decision: D5` trailer.

### Task 4: Planner (D6)

**Files:**
- Create `lib/uform/planning/step.ex`, `plan.ex`, `planner.ex`.
- Tests: `test/uform/planning/planner_test.exs`, and `test/support/generators.ex` (StreamData generators, compiled in the test env through `elixirc_paths`).
- Modify `.worklog/README.md` to add D6.

**Interfaces:**
- `%Step{key, name, from, to, minutes, discount, transfer_from, transfer_note, importance, reasons, requires: [key], status: :pending | :done | :skipped, position: pos_integer | nil}`
- `%Plan{steps: [Step.t()], skipped: [Step.t()], total_minutes: non_neg_integer}`
- `Planner.plan(%GapAnalysis{}, Graph.t(), levels, experience_years) :: {:ok, Plan.t()} | {:error, {:cycle, [key]}}`
  - Estimate every gap. Gaps with `skip?` go to `skipped` (status `:skipped`) and count as satisfied.
  - Order the rest with Kahn's algorithm over the prerequisite edges between them. At each round, the ready set is sorted by `{importance_rank(:core = 0, :recommended = 1), minutes, name}`.
  - Number positions from 1. `requires` lists the prerequisite keys that are steps themselves.
  - `total_minutes` is the sum of the steps' minutes.

**Generators (`Uform.Generators`):** `dag_scenario/0` generates `{graph, levels, targets}`:
- 1–25 skills named `"s1"`, `"s2"`, and so on, with random complexity 0.5–1.5.
- Edges only from a higher index to a lower one (so the graph is acyclic), with random `min_level` 1–3.
- Random affinities with factor 0.1–0.6.
- Levels 0–4, and 1–6 random targets with levels 1–4 and random importance.

**Steps:**
- [ ] Write `planner_test.exs`. Example tests:
  - `"orders prerequisites first"`
  - `"breaks ties by importance, then minutes, then name"`
  - `"skips tiny steps and treats them as satisfied"`
  - `"goal already met gives an empty plan"`
  - `"returns {:error, {:cycle, keys}} for cyclic data"`
- [ ] Add `property` tests using `dag_scenario/0`:
  - every step's `requires` keys appear at an earlier position;
  - no key appears twice across `steps` and `skipped`;
  - every step has `from < to`;
  - `total_minutes` equals the sum of the steps;
  - `steps` and `skipped` together cover exactly the keys of `gaps`.
- [ ] Watch them fail, implement, watch them pass, and run `mix precommit`.
- [ ] Add D6 to the work log, then commit "Add priority topological planner with property tests", with the `Decision: D6` trailer.

### Task 5: Scheduler and replanner (D5, D6)

**Files:**
- Create `lib/uform/planning/availability.ex`, `schedule.ex`, `scheduler.ex`, `diff.ex`, `replanner.ex`.
- Tests: `test/uform/planning/scheduler_test.exs` and `replanner_test.exs`.

**Interfaces:**
- `%Availability{weekly_minutes: pos_integer, session_minutes: pos_integer (default 20), study_days: [1..7] (ISO weekdays), pace: :sprint | :steady | :gentle (default :steady), deadline: Date.t() | nil}`
- `%Schedule{sessions: [%{date: Date.t(), step_key: key, minutes: pos_integer}], finish_on: Date.t() | nil, total_minutes, daily_minutes, pace, fits_deadline: boolean | nil, suggestions: [suggestion]}`
  - `suggestion` is one of `{:switch_pace, pace, Date.t()}`, `{:drop_recommended, minutes_saved :: pos_integer}` or `{:extend_deadline, Date.t()}`.
- `Scheduler.schedule([Step.t()], Availability.t(), from :: Date.t()) :: {:ok, Schedule.t()} | {:error, :no_study_time}`
  - `daily_minutes` = `round(weekly_minutes × pace multiplier ÷ number of study days)`.
  - Walk the days from `from` (inclusive), and fill only study days.
  - Within a day, take the current step's remaining minutes in chunks of at most `session_minutes`, carrying a step over to the next day when the day runs out.
  - Only `:pending` steps are scheduled.
  - When there's a deadline and the path doesn't fit, set `fits_deadline: false` and compute the suggestions: faster paces that fit, the minutes saved by dropping `:recommended` steps, and extending the deadline to `finish_on`.
- `Scheduler.compare_paces([Step.t()], Availability.t(), Date.t()) :: %{sprint: Schedule.t(), steady: Schedule.t(), gentle: Schedule.t()}`
- `%Diff{added: [key], removed: [key], moved: [key], delta_minutes: integer, delta_finish_days: integer | nil}`
- `Replanner.diff(old :: [Step.t()], new :: [Step.t()], old_finish :: Date.t() | nil, new_finish :: Date.t() | nil) :: Diff.t()`. A key counts as moved when it is common to both lists but not in a **longest increasing subsequence** of the new positions taken in old order.
- `Replanner.rebase(done :: [Step.t()], Plan.t()) :: Plan.t()`
  - The done steps (status `:done`) come first, in their given order.
  - Then the plan's steps without the done keys, renumbered from 1.
  - `total_minutes` counts only the pending steps.

**Steps:**
- [ ] Write `scheduler_test.exs`:
  - `"splits steps into sessions on study days only"`: a Monday start, days Monday, Wednesday and Friday, 180 minutes a week, so 60 minutes a day.
  - `"carries a step over to the next study day"`.
  - `"pace multiplies daily minutes"`.
  - `"finish_on is the last session date; empty plan gives nil"`.
  - `"over-deadline paths get suggestions"`.
  - `"no study days or zero minutes is an error"`.
  - Property tests: the session minutes add up to the step minutes; no day exceeds `daily_minutes`; every session falls on a study day; step order is preserved.
- [ ] Write `replanner_test.exs`:
  - `"identical plans give an empty diff"`.
  - `"detects added and removed"`.
  - `"one moved step is reported alone"`: `[a, b, c]` → `[b, c, a]` gives `moved == ["a"]`.
  - `"rebase keeps done steps first and renumbers"`.
  - Property test: diffing a plan against itself is always empty.
- [ ] Watch them fail, implement, watch them pass, and run `mix precommit`.
- [ ] Commit "Add session scheduler and replan diffs", with the trailers `Decision: D5` and `Decision: D6`.

### Task 6: Persona Alex and `mix uform.plan` (D5, D6)

**Files:**
- Create `lib/uform/demo/personas.ex` and `lib/mix/tasks/uform.plan.ex`.
- Test: `test/mix/tasks/uform_plan_test.exs`.

**Interfaces:**
- `Uform.Demo.Personas.alex() :: %{name: "Alex", experience_years: 6, levels: %{key => level}, goal_template: "elixir-backend-developer", availability: Availability.t()}`
  - Levels: javascript 4, typescript 4, reactjs 4, nextjs 3, html 4, css 4, tailwind 3, jest 3, git 3, nodejs 2, rest-api 3, graphql 2, sql 1, docker 1, linux 1, figma 2.
  - Availability: 300 minutes a week, 20-minute sessions, Monday to Friday, `:steady`, deadline `~D[2027-06-30]`.
- `mix uform.plan [--persona alex] [--pace steady] [--from YYYY-MM-DD]` prints these sections:
  - Goal
  - Already met
  - Skipped (you know it), with the transfer source
  - Path: position, skill, from→to, hours, a discount like "−35% from React.js", and the prerequisites
  - Total
  - Finish date per pace, with "fits deadline" or "over by N days" and the suggestions
- The task only formats output; all the logic stays in `Uform.Planning`.

**Steps:**
- [ ] Write a test that runs the task with `--from 2026-12-07` (capture IO with `ExUnit.CaptureIO`) and asserts that the output contains `"Elixir backend developer"`, `"Path"`, a line for `Phoenix LiveView` with `React.js`, and `"Steady"`. Also assert that no step comes before its prerequisites (parse the positions).
- [ ] Watch it fail, implement it, then run `mix uform.plan --from 2026-12-07` by hand and sanity-check the hours. Expect a total around 100–160 hours; tune the data if it's absurd.
- [ ] Run `mix precommit`. Commit "Add persona Alex and mix uform.plan", with the trailers `Decision: D5` and `Decision: D6`.

---

## Work-log entries to paste (one line per field)

Use `day 2` if you commit on Sat 5 Dec, and `day 3` on Sun 6 Dec (CET).

### D4. Keep the curriculum as versioned data files compiled into a pure graph

- **When:** day 2
- **Area:** data
- **Context:** the kit's `parent_id` is only a category. Prerequisites, transfer and goals are ours to design, and Elixir and Phoenix aren't in the kit.
- **Options considered:** prerequisite tables in the DB from day one; hand-coded Elixir maps; versioned data files compiled into a `%Graph{}`.
- **Choice:** the kit JSON stays verbatim, alongside `.exs` files for extensions, prerequisites, affinities and goals, compiled by `Uform.Skills.Catalog`. The DB holds only user data and skills added by users or the AI (M2).
- **Why:** curriculum changes are reviewable diffs, the algorithms do no IO, and bad references fail at compile time. Trade-off: a new kit-level skill needs a deploy.
- **Agent's role:** the agent proposed the layout and drafted the curriculum data. I review the printed plan for Alex at Gate B.
- **Commits:** filled in by `scripts/decisions.sh`
- **Looking back:** filled in on day 5

### D5. Estimate time from level bands, transfer and real weekly availability

- **When:** day 2
- **Area:** domain model
- **Context:** a path must show its duration and fit a time budget. The signature features need savings from known skills that can be explained, and planning in short sessions.
- **Options considered:** fixed hours per skill; LLM-estimated hours; deterministic bands × complexity × transfer × experience, scheduled into sessions.
- **Choice:** bands of 2, 8, 20 and 40 h, a complexity factor, the best affinity discount capped at 60%, and an experience factor. Steps under 30 minutes are skipped with the reason shown. Sessions of 20 minutes by default fall on chosen days, with Sprint, Steady and Gentle paces.
- **Why:** every number can be explained on screen and tested, and the LLM may only explain or nudge within ±30%. Trade-off: the estimates are coarse.
- **Agent's role:** the agent proposed the model and the constants. I chose the signature features (skip what you know, fits your real life) that it serves.
- **Commits:** filled in by `scripts/decisions.sh`
- **Looking back:** filled in on day 5

### D6. Order steps with our own priority topological sort in a pure core

- **When:** day 2
- **Area:** architecture
- **Context:** prerequisites must come first, ties should favour core goal skills and quick wins, and replans must keep done steps and show what moved.
- **Options considered:** `libgraph` or `:digraph`; a hand-written Kahn's algorithm with a priority tie-break.
- **Choice:** Kahn's algorithm over the gap subgraph, with ready steps sorted by importance, then minutes, then name. Diffs use a longest increasing subsequence to report only the steps that truly moved. StreamData properties cover the invariants.
- **Why:** about 50 lines, no dependency, a deterministic order, and properties that check prerequisites-first on random graphs. Trade-off: we own the edge cases.
- **Agent's role:** the agent chose the algorithm and wrote the property tests first. I accepted it as part of the PRD.
- **Commits:** filled in by `scripts/decisions.sh`
- **Looking back:** filled in on day 5
