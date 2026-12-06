# Session cards: a fresh topic, task and quick check for every session

## Context

Today shows one block of coach notes for a whole step, and a step lasts weeks. In the dev data, Elixir 0→3 is 1782 min, about 89 twenty-minute sessions. Every one of them shows the same "Try this" micro-task, sized for 20 minutes, and the same carry-overs.

The carry-overs also repeat across steps. The `transfer_notes` prompt (`lib/uform/coach/prompts.ex:47`) sends the same block of known skills for every step and has no memory of earlier ones. So "Jest's describe/test maps to ExUnit" lands on Elixir, OTP and ExUnit, and the AI notes restate the planner's transfer note printed just above them. The step is read-only until "Check me" at the very end.

The PRD already planned per-session content. Its Today mock-up reads "20-min session 3/41: Ecto changesets" (`docs/PRD.md` ~line 218), but that part was never built. This change fills it in (Signature 2, C5).

**Goal:** each session feels like a new, small piece of progress. A learner opens Today and gets one topic, one short idea, one hands-on task, and a quick check that answers right or wrong at once. "Log 20 min" moves them to the next card.

## Decided with the user

- **Fresh task each session.** Not in-app lessons, and not just de-duplicated notes.
- **Quick check:** pick one of 3–4 choices. Right or wrong shows at once, with a one-line explanation.
- **Build:** the coach writes a topic list (syllabus) once per step. It writes the session cards in batches that build on each other when the learner reaches them, and it fetches the next batch ahead.
- **Parallel with M5:** in a worktree, coordinated with the M5 session (see "Working beside M5").
- **Work log:** fold into D10 rather than a new D15, because of the 200-line cap.

## After approval

1. Create the worktree and branch.
2. Save this design as `docs/plans/2026-12-06-session-cards-design.md`.
3. Write the task plan with superpowers:writing-plans.
4. Run it with superpowers:subagent-driven-development (`elixir-reviewer` after each task, `/ui-review` after the card).

## Goals, non-goals, anti-goals

- **Goals:**
  - a different card every session;
  - cards in a topic that build on each other (try → practise → use);
  - a visible sense of progress ("Topic 3 of 12 · Session 2 of 7", "2 of 3 right");
  - each carry-over said once, where it fits;
  - every call bounded, validated and with a visible fallback (D10, D11).
- **Non-goals (this round):**
  - hosted lessons or long explanations: the PRD's non-goal "we link to official docs, we don't host courses" holds, so a card is a pointer, not a course;
  - spaced review of wrong answers;
  - skipping a single topic;
  - streaks or points;
  - changing estimates from topics or check results;
  - changing the readiness check.
- **Anti-goals:**
  - Today leaving the learner with nothing to do while it waits on the coach: the step card, its actions and the reference notes stay usable, and the card falls back at the deadline;
  - a call on every reload: cards are stored;
  - runaway spend: every call is one the step needs anyway, and replans carry what's stored;
  - a wrong answer key shown as gospel: every answer comes with its explanation, and the AI badge stays.

## Approaches considered

1. **Batches that build on each other (picked).** A syllabus call per step, then one call per batch of up to 4 cards when the learner gets near it, with the next batch prefetched. The cards in a topic build on each other.
   - Elixir: 1 syllabus call plus about 24 batch calls, spread over weeks.
   - *My call, after the design review:* batches hold at most 4 cards, not a whole topic. A whole topic of 8 cards is 2,000–3,000 output tokens. The live `transfer_notes` call averages 960 tokens in 10.7 s, so 8 cards would often miss the facade's 20 s deadline and drop to the fallback.
2. **One call per session.** This is the simplest prompt, and it could adapt to the last check. But it means about 90 calls for Elixir and a wait at most session opens, and the cards repeat each other unless each call sees the earlier ones.
3. **Everything up front (dropped).** A single call for every card of a 30 h step is about 15k output tokens. It's slow, far past the app's limits, and thrown away on a replan or skip.

## Design

### Data: all in the step's `coach` JSON (no migration)

`path_steps.coach` already holds the notes, and every replan carries it to the new row (`Paths.step_changesets/3`, `lib/uform/paths.ex:310`). Session cards live beside the notes:

```
coach: {
  "notes": …, "model": …, "at": …,                 # unchanged
  "syllabus": {"topics": [{"title", "goal", "sessions", "carry_over": {"from","note"} | null}],
               "model", "at"},
  "cards":    {"<topic>.<batch>": [{"kind": "try|practise|use", "idea", "task", "doc_url" | null,
                                    "check": {"question", "choices": [..], "answer": i, "why"}}], …},
  "answers":  {"<topic>.<card in topic>": picked_index, …}
}
```

Each stored batch also records where it was dealt: `"first"` (the card in its topic that the batch starts at) and `"topic"` (the topic's title at write time). A new session length or a replan moves the batch cuts, so a card is read by its place in the topic (`card - first`). A stored batch that doesn't hold the card, or was dealt for another topic, counts as absent and is fetched again. An answer shows only on a card read that way.

`put_step_coach/3` merges only top-level keys, and a batch and its prefetch can finish together. So writes to `syllabus`, `cards` and `answers` go through a new function, `Paths.put_step_coach_in(scope, step_id, path, value)`. It sets one nested key in a single `UPDATE … SET coach = jsonb_set(…)` and is scoped to the user like `get_step/2`. Each batch has its own key, so two writes never touch the same key.

### Pure core: `Uform.Planning.Syllabus` (`lib/uform/planning/`)

Plain structs, no IO, written test-first, with StreamData properties.

- **`total_sessions(est_minutes, session_minutes)`** is `ceil(est / session)`, at least 1.
- **`normalize(weights, total)`**:
  - The model proposes `sessions` per topic. Code keeps at most `min(12, total)` topics (merging the smallest neighbours) and rescales so every topic has at least 1 session and the sum is exactly `total`.
  - Properties: the sum is exact; every topic has at least 1 session; the count is at most `min(12, total)`; the order is kept.
  - A topic has no upper bound on sessions, because batches cover any length.
- **`batches(topic_sessions)`** cuts a topic into consecutive batches of up to 4 cards.
- **`locate(syllabus, session_no)`** returns `{topic, card_in_topic, batch, card_in_batch}`.
  - Properties: monotonic; every session from 0 to total−1 maps to exactly one slot; past the end, it pins to the last card.
  - The card's kind comes from its position: the first card of a topic is "try", the last is "use", and the rest are "practise".
- **Session number:** `session_no` is `div(done_minutes, session_minutes)`, where `done_minutes` is `est_minutes − Progress.step_remaining[step.id]`. So each "Log" moves exactly one card. A replan or a new session length re-normalizes on read, keeping the topic count and order.

### Two new coach calls (through `Uform.LLM`, async, bounded, validated)

Both follow the `transfer_notes` pattern:

- a prompt in `Coach.Prompts`;
- a request in `Coach.Requests`;
- an embedded-schema module with `json_schema/1`, `parse/2`, `to_map/1` and `load/1`;
- a function in `Uform.Coach` that stores `:ai` answers and returns `:cached` or `:fallback` with a reason;
- a new kind in `Uform.LLM.Request`'s `@kinds`, with fixtures for Fake, Chaos and the recorded samples.

**Output budget:** each answer stays around 1,000 output tokens or less, to finish well inside the 20 s deadline (about 90 tokens a second, measured). Both calls set `max_tokens` to 2048, which leaves headroom for thinking at effort low. The builder records one live sample of each (`mix uform.llm.record`) and checks that it lands under about 12 s.

**`step_syllabus`**
- **Input:**
  - the step, the known skills and the goal;
  - `total_sessions`;
  - `<already_said>`: the carry-overs earlier steps' notes and syllabi already used, plus the planner's transfer note.
- **Output:** `{topics: [{title ≤ 50, goal ≤ 120, sessions 1..40, carry_over: {from: enum of known keys ∪ "experience", note ≤ 200} | null}]}`, with at most 12 topics and carry-overs on at most 4 of them.
- **No call when `total_sessions ≤ 3`:** a one-topic syllabus named after the step.
- **Fallback:** standard phases sized by `normalize` ("Get set up", "Core ideas", "Practise", "Build something small", "Review"). Badge "Standard plan". Not stored.
  - *As built:* the badge is "Standard session", the one the cards' fallback shows. A catalog skill's phases are getting started, core ideas, everyday patterns, project layout and tooling, and errors and debugging. A domain pack skill (key `u-…`, any field) gets phases and routines that assume no computer: getting started, core ideas, everyday practice, a small project of your own, and review.

**`topic_cards`**
- **Input:**
  - the step;
  - the syllabus titles, with the current topic marked;
  - the topic's goal and carry-over;
  - the batch's place ("cards 5–7 of 7") and its card kinds;
  - the session length (the task fits the session, minus about 3 minutes for the check);
  - the tasks this topic has already given, up to 8.
- **Output:** exactly n cards (n from `batches`), each `{kind, idea ≤ 180, task ≤ 260, doc_url (allow-listed) | null, check: {question ≤ 140, choices: 3..4 unique, each ≤ 80, answer index, why ≤ 180}}`.
- **Fallback:** one card per session, built from the topic.
  - The idea is the topic's goal, and the task is "Spend this session on <topic>, using a trusted guide".
  - The check is a "write down one thing you learned" line, with no choices.
  - Badge "Standard session". Not stored.

**Validation beyond the schema:**
- the answer index must be in range;
- choices must be unique and not blank;
- a `doc_url` that fails `DocLinks.allowed?/1` is dropped;
- a wrong card count is rejected as `:invalid_output`.

When cards are stored, code shuffles each card's choices with a fixed seed, so the right answer isn't always in the same place. The prompts are domain-neutral ("a hands-on task"), because M5 may ship non-software domain packs. For those, `doc_url` will usually be null under the allow-list, which is fine.

**Repetition fix for the existing notes (small):** the `transfer_notes` prompt also gets `<already_said>`, plus the rule "don't repeat these or the planner's transfer note; fewer carries_over is fine". Its schema doesn't change.

### When calls go out (Today)

On each load, Today makes sure these exist, in order, each at most once while a call is in flight (`CoachCalls.asking?`). Async keys are `{:syllabus, step_id}` and `{:cards, step_id, "<topic>.<batch>"}`:

1. the current step's syllabus;
2. the batch holding the current card;
3. the next batch: the next one in the topic, or the first batch of the next topic;
4. the *next step's* syllabus and its first batch.

Step 4 makes Mark done move straight to a ready card. These calls are ones each step needs anyway, and replans carry them. On a fresh path, the first step has nothing stored yet. Its card shows a skeleton with a status line ("Planning Elixir's topics…") through up to two calls in a row, and falls back if either call fails. The step card, its actions and the reference notes stay usable meanwhile. The demo seed stores recorded cards for the demo's current step, so the demo opens at once.

An answer that arrives after the step changed is stored but not shown, the same rule `@notes` follows today. Every failure reason, including M5's `:throttled`, renders through `CoachText.reason/1`.

### Today's session panel

From top to bottom:

1. When to study, as now.
2. The step card and its actions, as now: Mark done, Log, Check me, Skip.
3. **The session card (new),** on the AI tint with its badge:
   - "Topic 3 of 12 · Pattern matching" and "Session 2 of 7 · practise";
   - **The idea:** one or two sentences;
   - **Your task:** sized to the session, with code spans and an optional docs link;
   - **Quick check:** 3–4 choice buttons. A press shows a right or wrong mark and the explanation. The answer is stored through `pick_choice`, so a reload keeps it, and the topic's line shows "2 of 3 right".
4. The notice toast, as now.
5. **Reference:** the adjust suggestion stays visible. The rest of the coach notes moves behind a disclosure. "Try this" is hidden on Today, because the card's task replaces it.
6. The "I missed yesterday" zone, as now.

**Events:** `pick_choice` (step id, topic, card, index) acts only on the current card of the current step. `log` stays as it is: the re-read moves the card on.

**Path:** it keeps showing the full coach notes. A topic list in Path's step disclosure is optional (P2).

### UI process

The backend and the pure core come first. Then the card goes into the dev styleguide (`lib/uform_web/live/dev/styleguide_live.ex`) in 2–3 variants, with fixture data in each state: loading, a fresh card, answered right, answered wrong, and fallback. The user picks a variant. While waiting for the pick, the work goes on. If no pick has come by wiring time, the build takes the variant closest to the coach-notes block and flags that at the gate. The card is built with our own tokens and components (`uform_components.ex`, no daisyUI), and `/ui-review` runs at desktop and 375 px.

### Working beside M5 (agreed with the M5 session)

- **Branch:** work in a git worktree, on a branch off `main`. Never work in the main checkout, which belongs to M5.
  - Land with `--ff-only` if `main` hasn't moved. Otherwise merge `main` into the branch and resolve on this side.
  - Never rebase.
- **Tests and server:** run tests with `MIX_TEST_PARTITION=2` (`uform_test2`), because M5's Task 11 adds a migration. The dev server on :4000 is M5's, so browser checks use `PORT=4001`.
- **Shared files:**
  - M5 Task 4 (on main in about 1–2 h): the `:throttled` reason in `coach_text.ex`, and a per-user limit of 30 calls per 10 min in `LLM.ask/1`. The new calls fit within it.
  - M5 Task 9 (5 h or more away): the kind `:draft_domain_pack` and `Request.timeout_ms`, plus one function each in `prompts.ex`, `requests.ex`, `coach.ex` and `samples.ex`. Only end-of-list conflicts are expected.
  - No M5 task touches `today_live.ex`, `CoachCalls`, `paths.ex`, or the coach-notes area of `uform_components.ex`.
- **Work log:** D13 and D14 are M5's, and the log must stay under 200 lines. Session cards fold into D10 (the user's choice): one clause appended to D10's Choice line (two more call kinds, `step_syllabus` and `topic_cards`, for per-session cards), and no new lines. Commits that carry it end with `Decision: D10` and, where the fallbacks are involved, `Decision: D11`.

### Docs

- PRD: add the two calls to the C5 table, and a sentence under C5 (b) saying the micro-task is now per session.
- Save this design to `docs/plans/2026-12-06-session-cards-design.md`. *My call:* `docs/plans/` is where this repo keeps its milestone plans. The task plan goes beside it, written with superpowers:writing-plans.

## Left to the builder

- the exact prompt wording;
- the field caps within the output budget;
- the skeleton, badge and status copy within the design system;
- how to merge neighbouring topics in `normalize`;
- the order of tasks in the plan, provided the backend and the pure core come before the styleguide variants.

## Critical files

- **New:**
  - `lib/uform/planning/syllabus.ex`
  - `lib/uform/coach/step_syllabus.ex`
  - `lib/uform/coach/topic_cards.ex`
  - `priv/llm_fixtures/{step_syllabus,topic_cards}.json` (and `recorded/`)
  - a session-card component in `lib/uform_web/components/uform_components.ex`
- **Changed:**
  - `lib/uform/coach.ex`, `lib/uform/coach/prompts.ex`, `lib/uform/coach/requests.ex`, `lib/uform/coach/fallback.ex`, `lib/uform/coach/samples.ex`
  - `lib/uform/llm/request.ex` (kinds), `lib/uform/llm/chaos.ex`
  - `lib/uform/paths.ex` (`put_step_coach_in`)
  - `lib/uform_web/live/today_live.ex`, `lib/uform_web/live/dev/styleguide_live.ex`
  - the demo seed
  - `docs/PRD.md`, `.worklog/README.md`
- **Reused:**
  - `CoachCalls.ask/4` and `settle/5`, `Coach.Result`
  - `DocLinks.allowed?/1`
  - `coach_text`, `ai_badge`, `ask_again`, `disclosure`
  - `Progress.step_remaining`, `CoachText.reason/1`

## Verification

- **Tests:** `MIX_TEST_PARTITION=2 mix test`. No live LLM calls by default; `@tag :live_llm` covers the recorded samples.
  - Syllabus properties (StreamData).
  - Parse tests for both schemas: the `from` enum, choice and answer bounds, card count, allow-listed links.
  - `Uform.Coach` with Mox: `:ai` stored, `:cached`, `:fallback` with its reason (`:throttled` included), the step gone mid-call.
  - `put_step_coach_in` with two concurrent writes to different batches.
  - Today LiveView tests on `#session-card`:
    - the card shows;
    - picking a choice reveals the result and survives a reload;
    - `#log-session` moves to the next card;
    - nearing a batch's end prefetches the next batch;
    - Mark done lands on a ready card when the next step was prefetched;
    - a fallback shows its badge.
  - A Chaos test for the new kinds.
- `mix precommit` green.
- **In the running app** (worktree server on `PORT=4001`, Tidewave, a browser at desktop and 375 px):
  - open Today for the demo user;
  - step through 6 sessions with Log, crossing a batch boundary;
  - answer checks right and wrong, then reload;
  - Mark done to see the prefetched next step;
  - turn on `UFORM_CHAOS` faults to see both fallbacks;
  - check `llm_calls`: one syllabus call per step, one call per batch, and each latency under 20 s.
- **Reviews:** `/ui-review` after the card lands; `elixir-reviewer` before calling it done.
