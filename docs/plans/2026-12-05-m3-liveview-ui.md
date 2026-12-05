# M3 LiveView UI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development, one task at a time, in order. Steps use checkbox (`- [ ]`) syntax.

**Goal:** C1–C4 usable end to end in the browser, for a fresh user and for the demo guest: the profile wizard, gap analysis with add and remove, the learning path with pace and budget, and Today/Progress with done, skip, missed and replan diffs.

**Architecture:**
- Thin LiveViews over the M2 contexts (`Uform.Profiles`, `Uform.Paths`) and the pure core. LiveViews never touch `Repo`.
- The design system is already built (D9): read `docs/design.md`, and use only `core_components.ex`, `uform_components.ex` and `Layouts.app`.
- "Today" is the browser's local date. `UformWeb.LocalDate` assigns `@today` on mount from the LiveSocket connect param `today`, and falls back to UTC. Every context call that needs a date gets `@today`.
- Data loads only in the **connected** mount (the local date exists only then). The disconnected render shows `skeleton`s.
- Every screen subscribes to `Profiles.subscribe/1` and `Paths.subscribe/1` when connected. PubSub handlers only **re-read**. A new path version is generated (`Paths.generate/2`) **only** in the event handler that changed the plan's inputs: goal set, goal skill added, removed or included, or profile skills saved.

**Tech Stack:** Phoenix 1.8.17, LiveView 1.2, Tailwind v4 (own tokens), Phoenix.PubSub, LiveViewTest with LazyHTML.

**Spec:** `docs/PRD.md` (C1–C4 rows, UI/UX, M3 milestone, D9) and `docs/design.md`. The context APIs are in `lib/uform/profiles.ex` and `lib/uform/paths.ex` (moduledocs and `@doc`s are the contract).

## Global Constraints

- Prefix shell commands with `export PATH=$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH`. Postgres runs on 5434. Never read `.env*`. Do not push. A dev server may already be running on :4000; don't start another one or kill it.
- **Routes:** every screen lives in the existing `live_session :require_authenticated_user` (login required: the data is per user). Each task replaces its `ShellLive` route; Task 6 deletes `UformWeb.ShellLive`.
- **Pages:** start with `<Layouts.app flash={@flash} current_scope={@current_scope} active={:section}>`, use one `<.header>`, set `page_title`, and give a unique DOM `id` to every form, button and region a test touches.
- **Copy:** follow `docs/design.md` page rules. Sentence case, buttons are verbs, the confirmation repeats the verb, no eyebrows, no all-caps, no `→` on buttons, no `A · B` strings. Durations, dates and levels go through `UformWeb.Format`.
- **Params:** event params are untrusted. Paces are matched against the strings `"sprint" | "steady" | "gentle"` (never `String.to_atom`). Skill keys and step ids go to the context, which validates them. An `{:error, _}` becomes a flash or an in-page `toast`, never a crash.
- **Tests:** LiveViewTest per flow, asserting with `has_element?/2,3`, `element/2,3` and `render_*` against the ids you added, never raw HTML. Use the `register_and_log_in_user` ConnCase setup and the Task 1 fixtures. No sleeps.
- **Style:** `@moduledoc` on every module; `@doc` and `@spec` on public non-callback functions. Keep LiveViews thin: data shaping goes in `UformWeb.PlanText` or a component.
- **Commits:** `mix precommit` is green before every commit. Every commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`, then `Decision: D9` as the very last line.

## Review Focus

- **A fresh user opens any section before finishing the wizard:** Today, Path, Gaps and Progress show an `empty_state` that links to `/profile` (no profile) or `/profile?step=goal` (no goal), and never crash. Each screen task has this test.
- **Tampered events:** an unknown skill key, a pace of `"turbo"`, or another user's step id shows an error message, changes nothing and doesn't crash the LiveView. Covered in Tasks 3, 4 and 5.
- **Two tabs:** a change made in one LiveView refreshes another one subscribed for the same user, and exactly one new path version is created per change. Covered in Task 3.
- **The wizard with bad input:** no study days, or no time per week, keeps the learner on the step with an inline error, and nothing is saved. Covered in Task 2.
- **End of the path, and non-study days:** with no pending step, Today shows "Path complete". On a day that isn't a study day, it names the next session's date. Covered in Tasks 1 and 5.

---

### Task 1: Foundations: local date, plan preview, text helpers, fixtures

**Files:**
- Create: `lib/uform_web/local_date.ex`, `lib/uform_web/plan_text.ex`, `test/support/fixtures/profiles_fixtures.ex`, `test/uform_web/local_date_test.exs`, `test/uform_web/plan_text_test.exs`.
- Modify:
  - `lib/uform_web/router.ex`: add `UformWeb.LocalDate` to the `:require_authenticated_user` live_session `on_mount` list, after `UserAuth`.
  - `lib/uform_web/user_auth.ex`: the fallback clause `signed_in_path(_)` (a fresh log-in, including the demo guest's) returns `~p"/today"` instead of `~p"/"`. The already-logged-in clause (re-authentication) still returns settings, and log-out still goes to `/`.
  - `lib/uform_web/controllers/demo_controller.ex`: seed with `LocalDate.from_param(params["today"], Date.utc_today())`.
  - `lib/uform/profiles.ex`: `preview_plan/2`.
  - `lib/uform/paths.ex` and `lib/uform/paths/progress.ex`: the `step_remaining` field.
- Tests: those files, plus updates to `test/uform/profiles_test.exs`, `test/uform/paths_test.exs`, `test/uform_web/user_auth_test.exs` and `test/uform_web/controllers/demo_controller_test.exs`.

**Interfaces (produced):**
- `UformWeb.LocalDate.from_param(value :: term(), utc_today :: Date.t()) :: Date.t()`. An ISO date string within one day of `utc_today` (time zones span UTC−12 to UTC+14) is returned; anything else returns `utc_today`.
- `UformWeb.LocalDate.on_mount(:default, params, session, socket)` assigns `:today`. It reads `get_connect_params(socket)["today"]` when connected, otherwise uses `Date.utc_today()`.
- `Uform.Profiles.preview_plan(Scope.t(), Date.t()) :: {:ok, Uform.Planning.Outcome.t()} | {:error, :no_profile | :no_goal | {:cycle, [String.t()]}}`. It equals `planning_input/2 |> Planning.build/1`, plans from the profile's own levels, and saves nothing.
- `%Uform.Paths.Progress{step_remaining: %{Ecto.UUID.t() => non_neg_integer()}}`: the remaining minutes of each pending step (est minus logged, as in the moduledoc). Add it to `@enforce_keys` and the type.
- `UformWeb.PlanText` (pure, doctested):
  - `names(Uform.Skills.Graph.t()) :: %{String.t() => String.t()}` maps skill keys to names.
  - `skill_name(names, key) :: String.t()` falls back to the key.
  - `reasons([reason], names) :: [String.t()]`. A `reason` is a core reason (`:goal | {:prerequisite_of, key}`) or a stored map (`%{"kind" => "goal"}`, `%{"kind" => "prerequisite_of", "key" => k}`). Output: `"Goal requires it"` first, then one line `"Needed for Phoenix, Ecto and OTP"` joining every `prerequisite_of`, with names joined by commas and " and ".
  - `finish_on(Progress.t()) :: Date.t() | nil`: the finish date at the selected pace (nil for `{:error, :no_study_time}`).
  - `today_session(Uform.Planning.Schedule.t(), Date.t()) :: {:today, minutes :: pos_integer()} | {:next, Date.t()} | :none`: the minutes scheduled on `today`, else the date of the first session, else `:none`.
- `Uform.ProfilesFixtures` (test support):
  - `profile_fixture(scope, attrs \\ %{})` saves a profile with string-key defaults: `"experience_years" => 6`, `"weekly_minutes" => 300`, `"session_minutes" => 20`, `"study_days" => [1, 2, 3, 4, 5]`, `"pace" => "steady"`, and `"skills"` reactjs 4, javascript 4, sql 1 (years 1).
  - `goal_fixture(scope, template \\ "elixir-backend-developer")`
  - `path_fixture(scope, today)`: profile, goal and `Paths.generate`; returns the path.
  - For a seeded state with progress, tests call `Uform.Demo.seed(scope, today)` directly.

- [ ] **Step 1: Write the failing tests**
  - `LocalDateTest`:
    - `"2026-12-06"` with utc `2026-12-05` → `~D[2026-12-06]`.
    - `"2026-12-04"` → `~D[2026-12-04]`.
    - `"2026-12-08"`, `"garbage"`, `nil` and `42` → `~D[2026-12-05]`.
  - `PlanTextTest` (doctests plus):
    - `reasons([{:prerequisite_of, "ecto"}, :goal, {:prerequisite_of, "phoenix"}], %{"ecto" => "Ecto", "phoenix" => "Phoenix"}) == ["Goal requires it", "Needed for Ecto and Phoenix"]`.
    - The same with stored maps gives the same output.
    - `today_session/2` on a schedule whose first session is next Monday → `{:next, monday}`. Two sessions today of 20 min each → `{:today, 40}`. No sessions → `:none`.
  - `profiles_test`:
    - `preview_plan/2` for a fixture profile and goal returns an Outcome whose `analysis.gaps` keys include `"elixir"`, and no path row is written.
    - It returns `{:error, :no_profile}` and `{:error, :no_goal}` for the missing inputs.
  - `paths_test`: after `log_session(scope, step.id, 30, today)` on a pending step with `est_minutes` E, `progress.step_remaining[step.id] == E - 30`.
  - `user_auth_test` and the session controller tests: redirects after a fresh log-in expect `~p"/today"`; log-out redirects stay `~p"/"`.
  - `demo_controller_test`: `POST /demo` with `%{"today" => Date.to_iso8601(Date.utc_today())}` still seeds and redirects to `~p"/today"`.

- [ ] **Step 2: Run them to verify they fail**
  Run: `mix test test/uform_web/local_date_test.exs test/uform_web/plan_text_test.exs test/uform/profiles_test.exs test/uform/paths_test.exs test/uform_web/user_auth_test.exs test/uform_web/controllers/demo_controller_test.exs`
  Expected: failures for the undefined modules and functions, and for the redirect path.

- [ ] **Step 3: Implement the interfaces above**
  `today_session/2` reads `schedule.sessions` (`%{date, step_key, minutes}`).

- [ ] **Step 4: Run the tests, then `mix precommit`**
  Expected: all green.

- [ ] **Step 5: Commit** "Plan from the browser's local date and add the screen helpers" (trailers per Global Constraints).

---

### Task 2: Profile wizard (C1)

**Files:**
- Create: `lib/uform_web/live/profile_live.ex`, `test/uform_web/live/profile_live_test.exs`.
- Modify: `lib/uform_web/router.ex` (`live "/profile", ProfileLive, :edit` replaces the shell route).

**Interfaces:**
- Consumes:
  - From Profiles: `get_profile/1`, `change_profile/3`, `save_profile/2`, `set_goal_from_template/2`, `graph/1`.
  - `Uform.Skills.Catalog.dev().goal_templates` (`key`, `kind`, `title`, `targets`).
  - `Paths.generate/2` and `@today`.
- Produces: the route `/profile?step=skills|goal|availability` (default `skills`), which other screens link to.

**Behaviour:**
- One LiveView with three steps, switched by `push_patch` on `?step=`. The steps are shown as a numbered stepper, because they really are a sequence. The stepper links to all three steps.
- **Skills:**
  - A search input (`#skill-search`, `phx-change`, `phx-debounce="200"`) lists up to 8 catalog and custom skills whose name contains the query, case-insensitive. Skills already picked are left out.
  - Clicking a result (`#add-skill-<key>`) adds it at level 2, 1 year.
  - Each picked skill shows its name, a `level_picker` (0–4), a years input and a remove button (`#remove-skill-<key>`).
  - The params are held in an assign of string-keyed attrs. The form is `to_form(Profiles.change_profile(scope, profile_or_new, params), action: :validate)`, rendered with `inputs_for` over `"skills"`.
  - Experience years and display name go on this step too.
- **Goal:**
  - Templates grouped by kind (Roles, Projects, Stacks), as radio cards (`#goal-<template_key>`) showing the title and target count.
  - The current goal's template is preselected when its title matches.
- **Availability:**
  - Time per week as a select of minutes: 60, 90, 120, 180, 240, 300, 360, 480 and 600, labelled with `Format.duration`.
  - Session length as a select: 15, 20, 25, 30, 45, 60.
  - `day_picker` for the study days; pace as a select (Sprint, Steady, Gentle); deadline as an optional `date` input.
- **Create mode (no profile yet):**
  - "Next" and "Back" keep the state in assigns and save nothing.
  - The last step's "Build my path" (`#build-path`) runs `save_profile`, then `set_goal_from_template`, then `Paths.generate(scope, @today)`, and navigates to `~p"/path"`.
  - On a changeset error it jumps back to the step that holds the error.
- **Edit mode (profile exists):**
  - Each step has a save button: `#save-skills`, `#save-goal`, `#save-availability`.
  - Saving skills or the goal also calls `Paths.generate`. The toast then says "Saved. Path updated to version N." when the version changed, otherwise "Saved."
  - Saving availability doesn't regenerate: the schedules are derived.

- [ ] **Step 1: Write the failing tests** in `profile_live_test.exs`:
  - `"fresh user builds a path through the wizard"`:
    - Search "elix" shows `#add-skill-elixir`. Adding `reactjs` and setting its level to 4 works.
    - Next, then pick `#goal-elixir-backend-developer`, then Next. Set the days, 300 minutes and Steady.
    - `#build-path` redirects to `/path`. `Profiles.get_profile(scope)` has reactjs at level 4, and `Paths.active_path(scope).version == 1`.
  - `"no study days keeps you on availability"`: submitting availability with no days shows the day picker error and creates no profile.
  - `"editing the goal creates a new version"`: with `path_fixture`, open `?step=goal`, pick `#goal-elixir-phoenix-stack`, then `#save-goal`. The active path is version 2, and the page shows the "version 2" toast.
  - `"editing availability does not create a version"`: `#save-availability` with 600 minutes leaves the version at 1, and the profile's `weekly_minutes` is 600.

- [ ] **Step 2: Run them to verify they fail** (`mix test test/uform_web/live/profile_live_test.exs`). Expected: the route is missing or the LiveView is undefined.
- [ ] **Step 3: Implement `UformWeb.ProfileLive`** per the behaviour above.
- [ ] **Step 4: Run the tests, then `mix precommit`.** Expected: green.
- [ ] **Step 5: Commit** "Add the profile wizard".

---

### Task 3: Gaps (C2)

**Files:**
- Create: `lib/uform_web/live/gaps_live.ex`, `test/uform_web/live/gaps_live_test.exs`.
- Modify: the router (`live "/gaps", GapsLive, :index`).

**Interfaces:**
- Consumes:
  - From Profiles: `preview_plan/2` (Task 1), `get_profile/1` (active goal skills, with `excluded`), `graph/1`, `add_goal_skill/3`, `exclude_goal_skill/2`, `include_goal_skill/2`, `create_custom_skill/2`, `change_custom_skill/2`, `subscribe/1`.
  - `Paths.generate/2`, `Paths.subscribe/1`, and `PlanText`.

**Behaviour:**
- **Groups**, each a `<section>` with an id:
  - `#to-learn` holds `outcome.analysis.gaps`, split into "For your goal" (reasons include `:goal`) and "Needed first" (only `prerequisite_of`). Each row (`#gap-<key>`) shows:
    - the name and `origin_tag`, and `level_change` current → target;
    - `PlanText.reasons`, and the estimate and transfer badge from the plan step with that key (`outcome.plan.steps`, or `skipped`);
    - the "optional" tag for `:recommended`, and a remove button `#remove-<key>`.
  - `#known` lists `analysis.met` ("You're at proficient, the goal needs working") and `plan.skipped`, which shows its transfer note ("−50% from React.js leaves under 30 minutes").
  - `#removed` lists the excluded goal skills, each with "Add back" (`#include-<key>`). For `analysis.assumed`, it says "Treated as known. Needed for X and Y."
- **Remove:**
  - When the requirement has a `prerequisite_of` reason, open the `sheet` `#confirm-remove`: "Remove SQL? PostgreSQL and Ecto build on it, so uform will treat SQL as already known." Its confirm button is `#confirm-remove-button`.
  - Otherwise exclude directly.
  - Then `Paths.generate`, and the toast "Removed SQL. Path updated to version N."
- **Add a skill** (`#add-skill` opens the `sheet` `#add-skill-sheet`):
  - From the catalog: a search (`#catalog-search`), results `#catalog-<key>` (skills already in the goal are disabled and marked "in your goal"), and a target `level_picker` (min 1, default 2). Then `add_goal_skill`.
  - Your own skill: form `#custom-skill-form` with the name, target level and an optional "builds on" select of catalog skills, which becomes one prerequisite at `min_level` 2. Then `create_custom_skill` and `add_goal_skill(new_key)`.
  - After either: `Paths.generate`, and the toast "Added GraphQL. Path updated to version N."
- **Errors** (unknown key, changeset): a toast, and nothing else changes.
- **PubSub** `{:profile_changed, _}` and `{:path_changed, _}` re-read only.

- [ ] **Step 1: Write the failing tests:**
  - `"shows goal skills, prerequisites and known skills"`: with `path_fixture`, `#gap-elixir` is in `#to-learn` with "Goal requires it", `#gap-sql` is under "Needed first", and the known section exists.
  - `"removing a prerequisite warns, then treats it as known"`:
    - `#remove-sql` opens `#confirm-remove` mentioning PostgreSQL. Confirming moves `sql` to `#removed`.
    - The active path is version 2, and its stored diff `"removed"` includes `%{"key" => "sql"}`.
  - `"removing a goal skill needs no confirmation"`: `#remove-docker` excludes directly (no sheet).
  - `"adding back restores it"`: after removing docker, `#include-docker` puts `#gap-docker` back.
  - `"adds a catalog skill at a target level"`: `#add-skill`, search "graph", `#catalog-graphql` at level 2, then add. `#gap-graphql` is shown and the goal skill has origin `:user`.
  - `"adds a custom skill"`: name "Ash Framework", builds on elixir. `#gap-u-ash-framework` is shown.
  - `"unknown key is rejected"`: `render_click(view, "exclude", %{"key" => "nope"})` shows an error toast, and the version is unchanged.
  - `"a second tab refreshes and no extra version is made"`: open two GapsLive views for the same user, remove docker in one, and `render(other)` shows docker in `#removed`. `length(Paths.list_versions(scope)) == 2`.
  - `"no goal shows the way back"`: with only `profile_fixture`, an empty state links to `/profile?step=goal`.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement `UformWeb.GapsLive`.**
- [ ] **Step 4: Run the tests, then `mix precommit`.**
- [ ] **Step 5: Commit** "Add the gap analysis screen with add and remove".

---

### Task 4: Path (C3)

**Files:**
- Create: `lib/uform_web/live/path_live.ex`, `lib/uform_web/components/path_components.ex`, `test/uform_web/live/path_live_test.exs`.
- Modify: the router (`live "/path", PathLive, :index`).

**Interfaces:**
- Consumes:
  - From Paths: `progress/2` (path with steps, `next_step`, `paces`, `selected`, `step_remaining`), `skip_step/2`, `generate/2`.
  - From Profiles: `get_profile/1` (deadline, goal title), `save_profile/2` (pace and deadline only), `exclude_goal_skill/2`, `graph/1`.
  - `PlanText`.
- Produces: `UformWeb.PathComponents.path_step/1`, which Task 5 reuses. Its attrs:
  - `id`, `step :: PathStep.t()`, `names :: map()`, `state :: :current | :pending | :done | :skipped`, `remaining :: integer() | nil`, and an `actions` slot.
  - It renders `step_card` with the name, levels, `est_minutes`/`base_minutes`, `progress = est - remaining`, discount, transfer source name, transfer note and `PlanText.reasons`.
  - Also `step_state(PathStep.t(), next_step_id) :: atom()`.

**Behaviour:**
- **Header:** the goal title. The subtitle reads "11 steps, 153.7 h, version 3", with the remaining hours.
- **Pace comparison:** `segmented` `#pace` with the finish date of each pace, or "no time" for `{:error, :no_study_time}`. Its `set_pace` event saves the profile's pace only: no new version.
- **Budget:** `budget_meter` `#budget` for the selected pace.
- **Suggestions** (`#suggestions`), when the selected schedule has `fits_deadline == false`. One button per suggestion:
  - `{:switch_pace, p, d}` → `#suggest-pace-<p>`: "Switch to Sprint, finish Wed 28 Apr". Sets the pace.
  - `{:drop_recommended, m, d}` → `#suggest-drop`: "Drop the optional skills, save 28 h". Excludes the `skill_key` of every pending `:recommended` step, then calls `Paths.generate` once.
  - `{:extend_deadline, d}` → `#suggest-deadline`: "Move the deadline to Thu 8 Jul". Saves the deadline.
- **Steps:** the steps in position order, using `path_step` (`#step-<id>`). Pending steps get a ghost "Skip, I know it" (`#skip-<id>`) that calls `skip_step`.
- **Skipped:** `#skipped` lists the steps with status `:skipped`, the planner's and the learner's, as compact rows with their transfer note.

- [ ] **Step 1: Write the failing tests** (with `Demo.seed(scope, today)`. The seeded path fits its deadline, so the budget tests first `save_profile(scope, %{"deadline" => Date.to_iso8601(Date.add(today, 130))})`: Steady misses that deadline and Sprint makes it):
  - `"shows ordered steps with the first pending as current"`: `#step-<s3.id>` has `aria-current="step"`, and done steps show the check.
  - `"compares paces and switches without a new version"`: `#pace` shows all three. Clicking Sprint saves the profile pace `:sprint`, and `list_versions` length is unchanged.
  - `"suggests fixes when over budget"` (deadline `today + 130`): `#suggestions` contains `#suggest-pace-sprint` and `#suggest-deadline`. Clicking `#suggest-deadline` sets the profile deadline to the Steady finish date, and `#budget` no longer says "over by".
  - `"dropping optional skills makes one new version"` (deadline `today + 130`): `#suggest-drop` excludes docker, linux, github-actions and liveview, and the active version goes up by exactly 1.
  - `"skipping a step moves it to the skipped list"`.
  - `"pace turbo is rejected"`: `render_click(view, "set_pace", %{"value" => "turbo"})` leaves the pace unchanged and shows an error.
  - `"no profile shows the way to the wizard"`.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement `PathComponents` and `UformWeb.PathLive`.**
- [ ] **Step 4: Run the tests, then `mix precommit`.**
- [ ] **Step 5: Commit** "Add the path screen with paces, budget and suggestions".

---

### Task 5: Today (C4: done, skip, log, missed)

**Files:**
- Create: `lib/uform_web/live/today_live.ex`, `test/uform_web/live/today_live_test.exs`.
- Modify: the router (`live "/today", TodayLive, :index`).

**Interfaces:**
- Consumes:
  - From Paths: `progress/2`, `complete_step/2`, `skip_step/2`, `log_session/4`, `log_missed/2`, `subscribe/1`.
  - `Profiles.get_profile/1` (`session_minutes`), `PathComponents.path_step/1`, and from PlanText: `finish_on/1`, `today_session/2`, `names/1`.

**Behaviour:**
- **Header:** `Format.long_date(@today)`. The subtitle names the pace and the budget status: "Steady pace, over by 8 days", "on track for Thu 8 Jul", or "no deadline".
- **Session panel** (`#session`, `panel tone="today"`):
  - `today_session/2` gives "Today: 20 minutes" or "Next session Mon 7 Dec".
  - Below it, the `path_step` for `next_step` (state `:current`, with `remaining`).
  - Actions:
    - `#mark-done` "Mark done": `complete_step`.
    - `#log-session` "Log 20 min" (the profile's `session_minutes`): `log_session(..., @today)`.
    - `#skip-step` "Skip, I know it": `skip_step`.
  - A quieter `#missed-yesterday` "I missed yesterday": `log_missed(scope, Date.add(@today, -1))`.
- **Next up:** `#next-up` shows the following pending step's name and estimate.
- **Footer:** `progress_bar` (done of step count) and `budget_meter` `#budget`.
- **Confirmations** (an in-page `toast` `#notice`, replaced on each action). Every one ends with the new finish date and, when it moved, the shift:
  - Done: "Marked SQL done. Next: Elixir. Finish Thu 8 Jul, 2 days sooner."
  - Log: "Logged 20 min on Elixir. 29.4 h left on this step."
  - Skip: "Skipped Elixir. Next: ExUnit."
  - Missed: "Rescheduled from today. Finishing Thu 8 Jul 2027, 3 days later than planned." The shift is against `progress.path.finish_on`. The message also says "still within budget" or "over by N days".
- **States:**
  - `next_step == nil` → `empty_state` "Path complete", linking to Progress.
  - No profile or no path → an `empty_state` linking to the wizard.
  - `missed_this_week > 0` shows a quiet line: "1 missed day this week. The plan has already moved."

- [ ] **Step 1: Write the failing tests** (with `Demo.seed`):
  - `"shows today's step with its actions"`: `#session` names the third step, and `#mark-done`, `#log-session` and `#skip-step` exist.
  - `"mark done shows the next step and the new finish date"`:
    - Click `#mark-done`. `#session` names the fourth step, and `#notice` mentions "Next:" and "Finish".
    - `Paths.progress/2` `done_count` went up by 1.
  - `"log session lowers the remaining time"`: `step_remaining` for that step drops by `session_minutes`, and `#notice` says "Logged 20 min".
  - `"I missed yesterday reschedules from today"`: `#notice` says "Rescheduled from today", and `missed_this_week >= 1`.
  - `"skip moves on"`.
  - `"another user's step id is rejected"`: `render_click(view, "done", %{"id" => other_step.id})` shows an error, and nothing changes.
  - `"path complete"`: complete every pending step through `Paths.complete_step`, then the view shows "Path complete".
  - `"non-study day names the next session"`: profile study days are only `[Date.day_of_week(Date.add(today, 1))]`, so `#session` says "Next session".
  - `"no profile shows the way to the wizard"`.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement `UformWeb.TodayLive`.**
- [ ] **Step 4: Run the tests, then `mix precommit`.**
- [ ] **Step 5: Commit** "Add the Today screen: done, skip, log and missed".

---

### Task 6: Progress (C4 versions and diffs), the end-to-end flows, cleanup

**Files:**
- Create: `lib/uform_web/live/progress_live.ex`, `test/uform_web/live/progress_live_test.exs`, `test/uform_web/live/m3_flows_test.exs`.
- Modify: the router (`live "/progress", ProgressLive, :index`; remove the remaining `ShellLive` routes).
- Delete: `lib/uform_web/live/shell_live.ex`.

**Interfaces:**
- Consumes: `Paths.progress/2`, `Paths.list_versions/1`, `Profiles.graph/1`, `PlanText.names/1`, and the `diff_list/1` and `timeline/1` components.

**Behaviour:**
- **Stats row:** steps done of total, hours to go, and the finish date at the selected pace.
- **Done so far** (`#done-steps`): the done steps, each with the date of its `done_at`.
- **Versions** (`#versions`):
  - A `timeline`, newest first. Each item (`#version-<n>`) shows "Version n", an "active" tag on the current version, and the creation date.
  - It shows `diff_list` with the names, or for version 1 "First plan: N steps".

- [ ] **Step 1: Write the failing tests:**
  - `progress_live_test`:
    - With `Demo.seed` then a goal-skill exclusion and `Paths.generate`, `#version-2` shows the "Removed" group and `#version-1` "First plan".
    - `#done-steps` lists two steps.
    - With no profile, it shows an empty state.
  - `m3_flows_test`:
    - `"fresh user: wizard to first done step"`: register, then the wizard (as in Task 2), then `/gaps`: remove docker. Then `/path` lists steps. On `/today`, `#mark-done`, then `/progress` shows `#version-2` with docker removed.
    - `"demo guest lands on a living path"`: `post(conn, ~p"/demo")`, follow the redirect to `/today`; `#session` and `#budget` exist. `/progress` shows `#done-steps` with two steps.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement `UformWeb.ProgressLive`, remove `ShellLive` and its routes.**
- [ ] **Step 4: Run the full suite and `mix precommit`.**
- [ ] **Step 5: Commit** "Add the progress screen with version diffs".
