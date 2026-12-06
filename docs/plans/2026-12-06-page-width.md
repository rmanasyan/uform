# Page width Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One `max-w-5xl` column for the bar and every page; from `lg`, Today, Path and Gaps split into a main column and a 20rem side column, and Progress into two columns.

**Architecture:** `Layouts.app` drops its per-width column for one constant column; a new `Layouts.split/1` (main and aside slots) carries the split, and each screen's `:ready` branch and loading skeleton wrap their sections in it. The Gaps graph panel loses its centred overhang and takes the column's width.

**Tech Stack:** Phoenix 1.8 LiveView, HEEx, Tailwind v4, `Phoenix.LiveViewTest` + LazyHTML.

**Spec:** `docs/plans/2026-12-06-page-width-design.md`

## Global Constraints

- Work in `.claude/worktrees/page-width` (branch `page-width`); dev server on :4002; tests with `MIX_TEST_PARTITION=3`.
- Prefix shell commands with `export PATH=$HOME/.elixir-install/installs/otp/29.1.3/bin:$HOME/.elixir-install/installs/elixir/1.20.5-otp-29/bin:$PATH`.
- Don't touch `uform_components.ex`, `profile_live.ex` or `profiles.ex` (other sessions own them).
- Every commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` then `Decision: D9` as the last line.
- No daisyUI; our tokens and HEEx components only.
- Below `lg` nothing changes from today's stacking; split DOM order is main, then aside.

## Review Focus

- A screen's loading state at `lg` must already be split, or the main column snaps narrower when data arrives (pinned by each screen's skeleton step).
- A signed-out page (log in, sign up) must keep the same bar column as a signed-in tab (pinned in Task 1's test).
- Gaps' "Scroll sideways" caption must still show whenever the graph scrolls, now that the column is wider below `lg` (pinned in Task 3).
- Setup and empty states (`setup_needed`, `empty_state`) now sit in a 61rem column; check they don't read stretched (checked in the UI review, Task 5).
- Today's `#standing` loses `mt-10` only inside the split; the readiness sheet and notice live regions keep their places (pinned by the existing Today tests).

---

### Task 1: One column and the split

**Files:**
- Modify: `lib/uform_web/components/layouts.ex` (moduledoc of `app/1`, `width` attr, `column/2`, new `split/1`)
- Modify: `lib/uform_web/controllers/page_html/home.html.heex:1`, `lib/uform_web/live/dev/styleguide_live.ex:104` (drop `width="wide"`)
- Modify: `.worklog/README.md` (D9 Choice line: append the day-3 page-width decision)
- Create: `test/uform_web/live/page_width_test.exs`
- Modify: `test/uform_web/live/path_layout_test.exs:22-27`

**Interfaces:**
- Produces: `Layouts.split/1` with `slot :main, required: true`, `slot :aside, required: true`, `attr :id, :string, default: nil`, `attr :class, :any, default: nil`. Renders `div[data-split]` (`grid gap-10 lg:grid-cols-[minmax(0,1fr)_20rem] lg:items-start lg:gap-x-12`) holding `div[data-split-main].min-w-0.space-y-10` then `div[data-split-aside].min-w-0.space-y-10`.
- Produces: `Layouts.app` `width` values `~w(narrow default)`; column always `max-w-5xl`.

- [ ] **Step 1: Write the failing tests** in `page_width_test.exs`:
  - `"the bar and the page keep one column on the landing page and every tab"`: signed in (`register_and_log_in_user` + `Demo.seed`), for `~p"/"`, `/today`, `/path`, `/gaps`, `/progress`, `/profile`, `/users/settings`, the class of `header:has(#home-link) > div` and of `main` each contain `max-w-5xl`, and the header class is identical across all paths.
  - `"signed out, log in and sign up keep the same column as a tab"`: `header:has(#home-link) > div` class on `/users/log-in` equals the one on `/today` signed in.
  - Update `path_layout_test.exs` "keeps the default column…" to assert `main.max-w-5xl` and refute `main.max-w-3xl`.
- [ ] **Step 2: Run** `MIX_TEST_PARTITION=3 mix test test/uform_web/live/page_width_test.exs test/uform_web/live/path_layout_test.exs` → FAIL (app screens are `max-w-3xl`).
- [ ] **Step 3: Implement** in `layouts.ex`: replace `column/2` with the constant; `held?` stays `width == "narrow"`; add `split/1` with a `@doc`; rewrite the `app/1` doc's width paragraphs (one column for bar and page everywhere; narrow holds a form to `max-w-xl`; screens split with `split/1`). Drop `width="wide"` from both callers. Append to D9's Choice line: one `max-w-5xl` frame on every page, and from lg Today, Path and Gaps split into a main column and a 20rem side column, Progress into two (day 3; picked from mockups over a held reading width or a 768 px landing).
- [ ] **Step 4: Run** the two test files → PASS; `mix compile --warnings-as-errors`.
- [ ] **Step 5: Commit** `Give the bar and every page one column, with a split for side columns` (trailer `Decision: D9`).

### Task 2: Today and Path split

**Files:**
- Modify: `lib/uform_web/live/today_live.ex` (`render/1` `:ready` branch; `standing/1` drops `mt-10`; `session_skeleton/1`)
- Modify: `lib/uform_web/live/path_live.ex` (`render/1` `:ready` branch; `plan_fit/1` passes the pace a stacked layout from `lg`; `export/1` rows one column from `lg`; `path_skeleton/1`)
- Test: `test/uform_web/live/page_width_test.exs`

**Interfaces:**
- Consumes: `Layouts.split/1` (Task 1).

- [ ] **Step 1: Write the failing tests:**
  - `"Today puts the session in the main column and your path beside it"`: `has_element?(view, "[data-split-main] > #session")`, `has_element?(view, "[data-split-aside] > #standing")`.
  - `"Today's loading state is split the same way"`: render the disconnected HTML (`conn |> get(~p"/today") |> html_response(200)`) and assert `#today-loading [data-split-main]` and `#today-loading [data-split-aside]` exist.
  - `"Path leads with its steps, pace and export beside them"`: `[data-split-main] > section:has(#steps-title)` (use the steps section's real heading id) then `#skipped`; `[data-split-aside] > #plan-fit + #export`.
  - `"Path's loading state is split the same way"`: `#path-loading [data-split-main]`, `#path-loading [data-split-aside]`.
- [ ] **Step 2: Run** `MIX_TEST_PARTITION=3 mix test test/uform_web/live/page_width_test.exs` → the four new tests FAIL.
- [ ] **Step 3: Implement.** Today: `<Layouts.split>` with `<:main>` the `.session` and `<:aside>` the `.standing`; the readiness sheet stays after the split. Skeleton: the session panel in main, the standing placeholders (without their `mt-10`) in aside. Path: main is `.steps` then `.skipped`; aside is `.plan_fit` then `.export`. Pace: pass `class="lg:grid-flow-row"` to `.segmented` if it takes `class`, otherwise wrap it in a `div` whose `[&>#pace]:lg:grid-flow-row` does the same (no edits to `uform_components.ex`). Export rows add `lg:grid-cols-1`; their buttons `lg:justify-self-start`. Skeleton: rows in main; the pace panel in aside, its three cells `lg:grid-cols-1`.
- [ ] **Step 4: Run** `MIX_TEST_PARTITION=3 mix test test/uform_web/live/page_width_test.exs test/uform_web/live/today_layout_test.exs test/uform_web/live/today_live_test.exs test/uform_web/live/path_layout_test.exs test/uform_web/live/path_live_test.exs` → PASS.
- [ ] **Step 5: Commit** `Put Today's path and Path's pace and export in a side column` (trailer `Decision: D9`).

### Task 3: Gaps and Progress

**Files:**
- Modify: `lib/uform_web/live/gaps_live.ex` (`render/1` list branch; `gaps_skeleton/1`; `graph_view/1` panel and its comment; moduledoc paragraph on the graph)
- Modify: `lib/uform_web/live/progress_live.ex` (`render/1` `:ready` branch; `progress_skeleton/1`)
- Test: `test/uform_web/live/page_width_test.exs`, `test/uform_web/live/gaps_graph_test.exs`

**Interfaces:**
- Consumes: `Layouts.split/1` (Task 1).

- [ ] **Step 1: Write the failing tests:**
  - `"Gaps lists what to learn, with what's left out beside it"`: `[data-split-main] > #to-learn`, `[data-split-aside] > #left-out`; loading: `#gaps-loading [data-split-aside]`.
  - `"the graph takes the column's width, with no overhang"` (in `gaps_graph_test.exs`): `refute has_element?(view, ~s(#graph-view [style*="--graph-figure"]))`; the existing four-column caption assertion still holds.
  - `"Progress sets done steps and versions side by side under the figures"`: `#progress-stats + #progress-columns > #done-section + #versions-section`; loading: `#progress-loading #progress-columns-loading`.
- [ ] **Step 2: Run** the two test files → the new tests FAIL.
- [ ] **Step 3: Implement.** Gaps list: `<Layouts.split>` main `.to_learn`, aside `.left_out`; skeleton gains an aside placeholder (a heading bar and a sunk panel of three rows) in the split. Graph: the panel loses `lg:ml-[calc(…)]`, `lg:w-(--graph-figure)`, the `style` and the `figure_width` assign. Caption: the four-column rule ends where four columns fit (`sm:max-[59.125rem]:flex` for more than three; `min-[59.125rem]:flex` for more than four, replacing `lg:flex`), because a four-column graph (856 px + 42 px panel + 48 px page padding) fits from 946 px. Rewrite the comment and moduledoc sentence (the graph takes the column's width and scrolls past it). Progress: `.done_so_far` and `.versions` in `div#progress-columns.grid.gap-10.lg:grid-cols-2.lg:items-start.lg:gap-x-12`; the skeleton mirrors it as `#progress-columns-loading`.
- [ ] **Step 4: Run** `MIX_TEST_PARTITION=3 mix test test/uform_web/live/page_width_test.exs test/uform_web/live/gaps_graph_test.exs test/uform_web/live/gaps_layout_test.exs test/uform_web/live/gaps_live_test.exs test/uform_web/live/progress_layout_test.exs test/uform_web/live/progress_live_test.exs` → PASS.
- [ ] **Step 5: Commit** `Split Gaps and Progress, and let the graph take the column` (trailer `Decision: D9`).

### Task 4: Design doc

**Files:**
- Modify: `docs/design.md` (Page rules › Layout bullets; Skill graph › Size bullet)

- [ ] **Step 1: Rewrite** the Layout bullets: `width` is `narrow` (a form, held to `max-w-xl` from the edge) or `default`; one `max-w-5xl` column for the bar and every page, signed in or out, so nothing moves between pages; from `lg` a screen with a leading object splits with `Layouts.split` (main `minmax(0,1fr)`, aside 20rem, gap 3rem; below `lg` main then aside), and say which screens split and how (Today, Path, Gaps list, Progress's two columns; Profile, Settings, auth and landing don't). Drop the sentences about wide columns moving the shell's edge and about symmetric overhangs. Size bullet: the panel takes the column's width; it scrolls past that, and the caption's breakpoints.
- [ ] **Step 2: Check** `grep -n "max-w-3xl\|overhang\|wide column\|61rem" docs/design.md lib/` returns nothing stale.
- [ ] **Step 3: Commit** `Write the one-column page rule into the design doc` (trailer `Decision: D9`).

### Task 5: Verify

- [ ] **Step 1:** `MIX_TEST_PARTITION=3 mix precommit` → green.
- [ ] **Step 2:** `/ui-review` at desktop and 375 px on `/`, `/today`, `/path`, `/gaps` (list and graph), `/progress`, `/profile`, `/users/settings`, `/users/log-in` on :4002; fix what it finds, commit each fix with the trailer.
- [ ] **Step 3:** `elixir-reviewer` over `main..page-width`; fix, commit.
