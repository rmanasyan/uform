# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files. Linking decisions to git: each decision has an ID (`D1`, `D2`, …) in the order it was made; it is logged here in the same commit as the first code that carries it out, or earlier; every commit that carries it out ends with a `Decision: Dn` trailer (one line per decision), enforced by `.githooks/commit-msg`. `scripts/decisions.sh` lists the commits for each decision; by hand, `git log --grep="Decision: D4" --oneline` lists one decision's commits, and `git log --oneline -- .worklog/README.md` shows this log's history.

## About your build

| | |
|---|---|
| Stack you built in | Elixir 1.20 / OTP 29, Phoenix 1.8 (LiveView), PostgreSQL |
| Interface (API, CLI, UI, other) | Web UI (Phoenix LiveView) |
| Coding agent(s) and model(s) | Claude Code (desktop app) with Claude Opus 5.5; subagents on Opus, Sonnet 5.5 or Haiku 5.5 by task; plus the public superpowers skills plugin |
| LLM used in the agent feature | Claude Opus 5.5 (`claude-opus-5-5`) through the Messages API |
| Extensions built, if any | Skill graph (server-drawn SVG on Gaps); calendar (.ics) and Markdown export; any-domain skill maps (AI draft, review, make it my goal); deploy at uform.mnsn.pro with rate limits |

## Decisions

### D1. Build in Elixir with Phoenix LiveView, not Rust

- **When:** day 2
- **Area:** stack
- **Context:** distance "far" allows Rust or Elixir. My home stack is TypeScript on the frontend. Judges score idiomatic code, LLM-failure handling and a 3-minute UI demo.
- **Options considered:** Rust with Axum, Askama and HTMX; Elixir with Phoenix LiveView.
- **Choice:** Elixir 1.20 / OTP 29, Phoenix 1.8 LiveView, Ecto with PostgreSQL.
- **Why:** LiveView gives a rich real-time UI without a JS app, and OTP supervision, timeouts and `start_async` are the idiomatic answer to failing LLM calls. Trade-off: dynamic typing, in a paradigm I still read slowly.
- **Agent's role:** the agent compared both stacks against the scoring rules and recommended Elixir. I made the call. It then installed the toolchain and ran `mix phx.new`.
- **Commits:** `83477e2`, `04c77ec`
- **Looking back:** I'd pick Elixir again: `start_async`, timeouts and supervision carried D11's deadlines and fallbacks with little extra machinery, and LiveView kept every screen in one language. With more time I'd learn enough to review the pure core myself, not only through agent reviewers.

### D2. Drive the build from a PRD, with enforced decision trailers

- **When:** day 2
- **Area:** agent setup
- **Context:** five days in a far stack, judged partly on agentic practice, with every decision traceable to its commits.
- **Options considered:** ad-hoc prompting in one long session; a PRD plus per-milestone plans, run by subagents with repo-level guardrails.
- **Choice:** the PRD and milestone plans live in `docs/`, and the work is done by subagents with review gates; Claude Code hooks, subagents and commands, plus Tidewave MCP; git hooks reject unknown or misplaced `Decision:` trailers; day 3: session logs exported as the conversation only (images, signatures and internal records dropped, secrets and identity redacted at run time), with a leak check in pre-commit and CI.
- **Why:** the plans carry the design across fresh agent contexts, and the hooks make the work-log rules hard to forget. Trade-off: about an hour of setup before any product code.
- **Agent's role:** the agent ran a brainstorming session, asked the clarifying questions and wrote the PRD. I made the product calls: the signature features, scope, auth, no daisyUI, and Dokploy. It wrote the hooks test-first.
- **Commits:** `862d179`, `181ab14`, `72128c0`, `6765129`, `c2ce54d`, `b47d930`, `bdd4974`, `c2131ef`, `683aef6`, `dfb2793`, `eb1192a`, `918f615`, `3bfdc1a`, `695a50f`, `5e7bfd8`, `5897887`
- **Looking back:** Worth the hour: the plan and ledger files carried rulings across fresh agent contexts, and the hook kept each decision's commits listable. I'd isolate parallel worktrees from day one; they shared one dev AI budget and set off each other's live reloads.

### D3. Test the pure core first, and gate every push on the same checks

- **When:** day 2
- **Area:** testing and tooling
- **Context:** users trust the planner's ordering and budget maths. Judges read the code for idiom. LLM calls must never run in CI.
- **Options considered:** example tests only; StreamData properties for planner invariants plus behaviour mocks; browser end-to-end tests as the main safety net.
- **Choice:** ExUnit with doctests, StreamData properties, Mox for `Uform.LLM`, `Req.Test` for HTTP, and LiveViewTest; `mix precommit` (warnings as errors, format, Credo strict, Sobelow, tests), run locally and in GitHub Actions.
- **Why:** invariants catch ordering bugs that examples miss, and mocks keep tests fast and free. Trade-off: browser checks stay manual (qa-verifier at the gates).
- **Agent's role:** the agent proposed the strategy and wired the tooling. When Sobelow flagged the missing CSP, it added a nonce-based CSP plug, test-first, instead of silencing the check.
- **Commits:** `1d81cbd`, `773b1b9`
- **Looking back:** I'd keep the properties and mocks: over 1,400 tests and no live calls. Browser checks still caught what LiveViewTest missed, like a Gate D blocker where the pace buttons sent an empty value, so with more time I'd script the demo path end to end.

### D4. Keep the curriculum as versioned data files compiled into a pure graph

- **When:** day 2
- **Area:** data
- **Context:** the kit's `parent_id` is only a category. Prerequisites, transfer and goals are ours to design, and Elixir and Phoenix aren't in the kit.
- **Options considered:** prerequisite tables in the DB from day one; hand-coded Elixir maps; versioned data files compiled into a `%Graph{}`.
- **Choice:** the kit JSON stays verbatim, alongside `.exs` files for extensions, prerequisites, affinities and goals, compiled by `Uform.Skills.Catalog`. The DB holds only user data and skills added by users or the AI (M2).
- **Why:** curriculum changes are reviewable diffs, the algorithms do no IO, and bad references fail at compile time. Trade-off: a new kit-level skill needs a deploy.
- **Agent's role:** the agent proposed the layout and drafted the curriculum data. I review the printed plan for Alex at Gate B.
- **Commits:** `45f6b3a`, `adccf64`, `223a318`, `fb4b827`, `68febc2`, `9a364bc`, `51d45f5`, `adb4311`
- **Looking back:** The layout held: the catalog files were last touched on day 2, and day 3's skill maps went in as custom skills in the database, so the deploy-per-skill cost never came up. I'd check the agent-drafted prerequisites against more than one persona.

### D5. Estimate time from level bands, transfer and real weekly availability

- **When:** day 2
- **Area:** domain model
- **Context:** a path must show its duration and fit a time budget. The signature features need savings from known skills that can be explained, and planning in short sessions.
- **Options considered:** fixed hours per skill; LLM-estimated hours; deterministic bands × complexity × transfer × experience, scheduled into sessions.
- **Choice:** bands of 2, 8, 20 and 40 h, a complexity factor, the best affinity discount capped at 60%, and an experience factor. Steps under 30 minutes are skipped with the reason shown. Sessions of 20 minutes by default fall on chosen days, with Sprint, Steady and Gentle paces.
- **Why:** every number can be explained on screen and tested, and the LLM may only explain or nudge within ±30%. Trade-off: the estimates are coarse.
- **Agent's role:** the agent proposed the model and the constants. I chose the signature features (skip what you know, fits your real life) that it serves. While building, the controlling agent ruled that prerequisites expand only from gaps (a skill you already have covers its own prerequisites) and tuned the demo data (functional programming complexity 0.5 plus a React→FP affinity) so the plan visibly skips what Alex knows.
- **Commits:** `212dfcb`, `603656d`, `8bac591`, `01366e1`, `d087389`, `d787069`, `3da0abf`, `fe455f0`, `91b98a5`, `190ba4a`, `d6e02bd`, `423ee60`, `1d3add1`, `cb02d56`
- **Looking back:** Deterministic bands were the right base: every number can be explained on screen. But the constants were tuned on one persona, down to a React→FP affinity so Alex visibly skips, and never checked against real study time; next I'd calibrate them from logged sessions.

### D6. Order steps with our own priority topological sort in a pure core

- **When:** day 2
- **Area:** architecture
- **Context:** prerequisites must come first, ties should favour core goal skills and quick wins, and replans must keep done steps and show what moved.
- **Options considered:** `libgraph` or `:digraph`; a hand-written Kahn's algorithm with a priority tie-break.
- **Choice:** Kahn's algorithm over the gap subgraph, with ready steps sorted by importance, then minutes, then name. Diffs use a longest increasing subsequence to report only the steps that truly moved. StreamData properties cover the invariants. Day 3: each step is estimated (and skipped) at its pick with the levels the earlier steps reach (Ecto after SQL 1→2 gets SQL at 2), so Gaps and Path agree and finishing the next step never re-estimates the rest.
- **Why:** about 50 lines, no dependency, a deterministic order, and properties that check prerequisites-first on random graphs. Trade-off: we own the edge cases.
- **Agent's role:** the agent chose the algorithm and wrote the property tests first. I accepted it as part of the PRD. Day 3: the agent traced a Gaps/Path split from the M3.5 reviews to transfer taken from starting levels, and chose this over making Gaps read the stored estimates.
- **Commits:** `7b85b60`, `c2845e9`, `01366e1`, `d087389`, `d787069`, `3da0abf`, `488a32f`, `190ba4a`, `d6e02bd`, `423ee60`, `65dacc3`, `d2ff573`, `a1390a2`
- **Looking back:** Kahn's ordering held; the estimates attached to it didn't. Gate D found Gaps and Path disagreeing on Ecto (−15% against −8%), and the root cause, transfer from starting levels, took a second fix on day 3. I'd write the estimate-stability property first.

### D7. Use phx.gen.auth accounts with a one-click guest demo

- **When:** day 2
- **Area:** security and accounts
- **Context:** the deployed app is public. Without accounts anyone could change another person's profile and progress, and judges must be able to try it without signing up.
- **Options considered:** guest-only accounts with a private link; an owner passcode with a read-only public demo; phx.gen.auth email accounts plus a guest demo.
- **Choice:** Phoenix 1.8 phx.gen.auth (magic link, scopes, pbkdf2), with a nullable email for guests. "Try the demo" creates a guest seeded with persona Alex, which expires after 7 days. Production mail goes through iCloud SMTP. Day 3: the seed drops Docker after version 1, before any progress, so Progress shows version 2 with the landing page's diff; Alex's skills get varied years; day 3: `mix uform.demo.reset` reseeds the dev learner for the video, keeping the coach answers already written for the same steps.
- **Why:** the generator is the idiomatic Phoenix answer, and its Scope pattern isolates every query by user. Guests remove signup friction. Trade-off: an email provider in production, plus a purge job.
- **Agent's role:** the agent first proposed guest-only accounts. I asked whether my iCloud SMTP would work with phx.gen.auth, which turned it into real accounts plus a guest demo. Day 3: the agent seeded the replan before progress so its diff matches the landing page; I approved varied skill years.
- **Commits:** `6915d5d`, `393c75e`, `6eb8e87`, `6f0f9e3`, `ed622ef`, `fe3138d`, `c75efe7`, `9f65097`, `11a53d7`, `6bbf8b7`, `d288287`, `695a50f`
- **Looking back:** Real accounts were the better call, and came from my SMTP question, not the first proposal; magic links arrive in production. Still, guests are told to add an email to keep their path, never that it's deleted after seven days.

### D8. Persist versioned paths and derive the schedule on read

- **When:** day 2
- **Area:** data
- **Context:** C4 needs done steps to survive replans, with a diff between versions. The schedule changes every time the learner misses a day or switches pace.
- **Options considered:** mutate one path in place; store every planned session; versioned paths with immutable done steps and a time log, with schedules computed on the fly.
- **Choice:** `learning_paths` versions (active or superseded) and `path_steps`; done steps carry into the next version through `Replanner.rebase/2`, with the diff stored as JSON. `study_sessions` logs done and missed time; the pure Scheduler derives the schedule from the remaining minutes and today's date. Skill keys are strings, and each user has one profile. Day 3: exports render the same derived schedule (.ics at a chosen local time, Markdown); switching between a skill map and a software goal keeps only the new goal's own done steps, and the diff marks the dropped done ones.
- **Why:** a replan is a pure function plus one Multi, "I missed yesterday" is just a recompute from today, and no stale planned rows exist. Trade-off: the schedule is recomputed on every view, which is cheap at this size.
- **Agent's role:** the agent derived the tables from the pure core's structs and chose derived schedules. The PRD's original table list was revised after the M1 review.
- **Commits:** `63db438`, `30de38d`, `f7ec98d`, `6eb8e87`, `b7fdb02`, `980162d`, `d66f4d9`, `6a6803b`, `428d25a`, `fe592ca`, `2cdbf13`, `d75be19`, `947c5be`, `4b7e377`, `fdb3ff7`, `4903079`, `ec3fba6`, `5c55116`, `2ee8849`, `3e84db2`, `6c383fb`, `46e81ef`, `a5db4c0`, `5bf6047`
- **Looking back:** Deriving the schedule paid off: a missed day is a recompute, and both exports reuse it. Gaps remain: no stored time zone (today is the browser's date), and done steps carry only from the previous version, so leaving a skill map doesn't restore older ones.

### D9. Build the UI in LiveView with our own design system

- **When:** day 2
- **Area:** UI
- **Context:** the video shows C1–C4 in about 90 seconds, and I asked for an owned design rather than a component kit. LiveView keeps all state on the server, next to the contexts.
- **Options considered:** LiveView with daisyUI (the generator default); a JS SPA on a JSON API; LiveView with our own Tailwind tokens and HEEx components.
- **Choice:** daisyUI removed; tokens in `@theme` (light only, AA contrast checked); `core_components` rewritten plus `uform_components`; a `/dev/styleguide` page; "today" comes from the browser's local date. Graph SVG is rendered on the server later (M5). Day 3: re-directed with the Hallmark skill after M3 (theme Console, light only, a new wordmark and favicon); the first pass read as generated. Gaps toggles to a server-drawn SVG graph laid out in Elixir (M5). Day 3: one `max-w-5xl` column for the bar and every page, so nothing moves between pages; from lg, Today, Path and Gaps split into a main column and a 20rem side column, and Progress into two (picked from mockups over holding app text to a reading width, or a landing page squeezed to 768 px).
- **Why:** one language end to end, the design is ours to change, and every component state is visible in one place. Trade-off: we build and test every component ourselves.
- **Agent's role:** I set the rule (no daisyUI). The first pass was the agent's direction with the frontend-design skill (mist, spruce and sunrise; Geologica display face; an estimate bar that hatches the time transfer saves) with its components and screens, which I judged generated. I chose the Hallmark skill and asked for light only and a one-face wordmark with only the "u" coloured; the agent ran the Hallmark redesign (theme, tokens, wordmark, components, every screen), with design and code reviews at each step, and checked contrast. For page width the agent mocked three options and then each screen's split on the live app; I picked the wide column with side columns.
- **Commits:** `aa593e0`, `9126bc1`, `d6a63ea`, `dbee4cd`, `ef8ff1e`, `a6e27c9`, `e759101`, `23d6f62`, `eb48553`, `81a8cc3`, `ef1c04b`, `1ca6ad6`, `a70c4e7`, `f37319d`, `8a05f33`, `42c8edc`, `e2493c6`, `b3c5ae9`, `65e6e74`, `1de17e4`, `9230460`, `600fd1a`, `c5a315f`, `629a8e5`, `f02ccaf`, `add2477`, `1446d70`, `1a8312d`, `d1ca416`, `934cd1f`, `c69b546`, `169e133`, `32cd67e`, `8f56a0f`, `48fcd17`, `7bae820`, `371cf35`, `63ea789`, `b6e95d8`, `f171f70`, `679a939`, `af6e564`, `da6db93`, `25e2039`, `5023aba`, `38df280`, `e97925a`, `c75efe7`, `f07c456`, `62f07fd`, `993f210`, `02277f5`, `d4ae343`, `7ef920e`, `17c8155`, `53b9eb9`, `4627c2f`, `81cd1ba`, `bf75619`, `cc3c3fa`, `a15ab4e`, `d660b43`, `4fe4057`, `fb566b8`, `b922658`, `dd06758`, `c30bbd4`, `b7b249c`, `17ed4fb`, `9b790e1`, `2ae508f`
- **Looking back:** Owning the design system was right; building every screen before choosing a direction wasn't. I judged the first pass generated only once every screen existed, so the Hallmark redo touched about 6,300 lines overnight; D12, picked from mockups first, about 800.

### D10. Call Claude over raw HTTP behind a behaviour, with structured outputs

- **When:** day 3
- **Area:** agent feature
- **Context:** C5 needs four kinds of LLM call whose answers may name only catalog skills, each under a token limit and testable offline, and there's no official Elixir SDK.
- **Options considered:** a community SDK; free-text answers parsed by hand; raw `POST /v1/messages` through Req behind a `Uform.LLM` behaviour, with JSON-schema structured outputs.
- **Choice:** Anthropic (Req), Fake (serves hand-written fixtures; real recordings are checked by `SamplesTest`) and Chaos adapters; `claude-opus-5-5` at `effort: low`; `max_tokens` of 2048, 3000, 1024 and 2048; skill keys as a schema `enum` from the learner's graph, re-checked by Ecto embedded changesets that also clamp numbers and lengths; the API's server-side refusal fallback on by default, off by config; a goal change keeps the learner's added skills; the transfer-notes adjustment is advisory (shown, never applied to estimates); day 3: two more kinds, `step_syllabus` and `topic_cards` at 2048, give every study session its own card from a per-step topic list, in batches of up to four that build on each other, stored in the step's coach JSON.
- **Why:** the enum makes an off-catalog skill impossible to express, changesets cover what the schema dialect can't, and Mox, `Req.Test` and fixtures keep tests free. Trade-off: we own the HTTP and the error mapping, and thinking tokens count against tight limits.
- **Agent's role:** I chose the stack and the model; the agent chose raw HTTP via Req (there's no official Elixir SDK), planned the behaviour, schemas and limits from the API reference, and turned the server-side refusal fallback on by default as that reference recommends, telling me so.
- **Commits:** `783ef0b`, `d273d54`, `23e165b`, `12d6707`, `ec5397b`, `b80d95b`, `e093c16`, `897e27f`, `1d6c522`, `f64a62d`, `6e28bbd`, `78cb44c`, `b014917`, `89ac9b1`, `0ed8146`, `a572013`, `27d81bf`, `b66f641`, `68c44c3`, `480e0dd`, `393cb8d`, `402ca15`, `d77dfd8`, `f9964a8`, `517d86f`, `0ccbffc`, `99ef785`, `3652816`, `04b0dcd`, `9860fd7`, `e7e93dd`, `76b35e6`, `a4d980c`, `6f42196`, `30a9ca0`, `1c0444b`, `92796f5`, `b2e84b7`, `7aac8b6`, `17445b5`, `2d32edc`, `f2fc9f7`, `9b39d12`, `7f84e70`, `e534e82`, `b46a4e0`, `57af6f0`, `861974d`, `54faebb`, `03b6eae`, `43a643d`
- **Looking back:** Structured outputs over raw HTTP held as call kinds were added, with one Elixir trap: maps sent schema keys sorted, so the model wrote what to look for before the question, and 1 call in 5 came back blank. I'd order fields from the start.

### D11. Degrade every LLM call to a visible, deterministic fallback

- **When:** day 3
- **Area:** reliability
- **Context:** judges score the agent feature when calls fail, and the anti-goals forbid a stuck or blank app while the LLM is down.
- **Options considered:** retry until success behind a spinner; hide AI blocks on error; bounded calls with a deterministic stand-in and a visible status on every AI block.
- **Choice:** `start_async` calls bounded at 20 s by the facade; Req retries 429, 529 and 5xx twice, honouring `retry-after` (one beyond the cap falls back at once); a `:fuse` circuit (3 failures in 30 s, open 30 s); a daily token budget counted from `llm_calls`; `stop_reason` and changeset checks; the last good answer cached; fallbacks (keyword matcher, standard notes, a diff sentence, a self-check list); an AI, saved or fallback badge with the reason; a per-user chaos panel under `UFORM_CHAOS=1`; an LLM page in LiveDashboard for calls, tokens and failure reasons.
- **Why:** each failure has one owner and a tested stand-in, and the chaos panel shows it live. Trade-off: fallback text is plainer, and injected faults stay per user and never open the shared circuit.
- **Agent's role:** the PRD set the strategy. The agent mapped each status and `error.type` to a reason, added `:unavailable`, `:bad_request` and `:off_catalog` (an answer naming a skill outside the catalog) to the PRD's list, and chose per-user chaos faults.
- **Commits:** `783ef0b`, `d273d54`, `23e165b`, `12d6707`, `ec5397b`, `b80d95b`, `e093c16`, `897e27f`, `1d6c522`, `f64a62d`, `6e28bbd`, `5bfe2bd`, `f92d1cf`, `21e5a59`, `59ca4f2`, `27a1b89`, `0bc6767`, `811ecf6`, `9da6bab`, `0ed8146`, `a572013`, `27d81bf`, `b66f641`, `68c44c3`, `480e0dd`, `393cb8d`, `f74a545`, `402ca15`, `4cbca3a`, `18002fc`, `6dc4d85`, `7799840`, `d75be19`, `5541297`, `993f210`, `4066827`, `381e860`, `94d0d8d`, `2c0e620`, `b21155e`, `4601b44`, `76b35e6`, `6f42196`, `7aac8b6`, `f2fc9f7`, `57af6f0`, `861974d`, `54faebb`, `a7360c3`, `03b6eae`
- **Looking back:** Same strategy; the chaos panel shows each fallback live, and production QA passed the timeout one. Late findings: the chaos timeout first held its task forever, and cold transfer notes took 15–25 s against the 20 s bound, so I'd set per-kind deadlines.

### D12. Revise D9's type and brand: a serif wordmark with a full stop, readings in the grotesk

- **When:** day 3
- **Area:** UI
- **Context:** in review I found the readings ("28.7 h", set in the mono with a wide "h") clunky on every screen, the hero not saying what uform is, the bars low in contrast and the hours column misaligned, and I asked to revisit the logomark (a dot, a weight, a serif).
- **Options considered:** readings in the mono with an italic serif "h", in serif figures, in grotesk figures on a sunk chip, or in grotesk figures with a small light "h"; wordmark in heavier Host Grotesk with an ink or amber dot, in Fraunces, Instrument Serif or Newsreader.
- **Choice:** wordmark "uform." in Newsreader 500 (self-hosted, OFL), the "u" amber and an ink full stop hidden from screen readers; every reading in Host Grotesk 500 with tabular figures and a small light unit after a no-break space, the mono kept for code; also a line-grey bar track, bright-amber progress, one left edge in the hours column with bars from zero, a reworded hero and Profile's save as one row that changes state.
- **Why:** a wordmark in its own face is what Hallmark asks of a product page, and readings in the body face keep the faces at two plus that one; it departs from the dealt Console theme's mono readings, recorded in `docs/design.md`.
- **Agent's role:** I named the problems and the directions to try; the agent drew side-by-side mockups, and I picked the wordmark, the reading style and the hero. I asked for Hallmark to check the result; its check moved the bars back to a shared zero, kept a space before the unit and cut the hero lede to one sentence. I raised the Profile save row; the agent planned and built every change, with reviews.
- **Commits:** `cb5adef`, `319459d`, `dd3fd95`, `53f9f53`, `378c111`, `10327a6`, `c4f24b3`, `3c9682a`, `f461727`, `574bdab`, `08798d3`, `0c25972`
- **Looking back:** Choosing from side-by-side mockups worked, and with readings behind one formatter and shared components, the change touched 14 files in under an hour. One cost I didn't foresee: a later review measured faded units at 3.42:1, below AA, and they came out of the fade.

### D13. Deploy as a Docker release on my VPS with Dokploy, guarded by rate limits

- **When:** day 3
- **Area:** deploy
- **Context:** judges must reach a public URL and try the AI without signing up, magic-link logins need mail that arrives, and a public app that spends LLM tokens invites abuse.
- **Options considered:** Fly.io; Gigalixir; Dokploy on my VPS.
- **Choice:** a `mix phx.gen.release --docker` image that Dokploy builds from `main` and serves at `uform.mnsn.pro`, whose `bin/server` runs the migrations before it starts; production config that refuses to boot without `PHX_HOST`, the SMTP login or `MAIL_FROM`; mail through iCloud SMTP (`smtp.mail.me.com:587`, STARTTLS with peer verification and SNI) via `gen_smtp`, from a configured sender; limits of 10 demo guests per IP an hour (behind the right-most `X-Forwarded-For` hop) and 30 AI calls per learner per 10 minutes, which fall back as "throttled" without opening the shared circuit.
- **Why:** the VPS is already mine, so the app and its Postgres sit on one box at no extra cost, and every push to `main` redeploys itself; failing at boot beats a deploy that quietly mails from a placeholder address. Trade-off: I run the box, and with no Docker locally the image is first built on Dokploy.
- **Agent's role:** I chose Dokploy on my VPS and the domain; the agent planned the release, the SMTP config and the abuse guards, smoke-tested the release locally, and provisioned Dokploy through its API with my go-ahead at each step; I pasted the secrets. The agent's own provisioning read-back printed the deploy-webhook token, and a reviewer's code evaluation printed the API key, into the session logs; I rotated both.
- **Commits:** `fdc2468`, `4601b44`, `1e2f2ae`, `a7360c3`, `5bf6047`
- **Looking back:** Dokploy worked: every push to main deploys, and the first deploy refused to boot without its secrets. But agent tooling leaked two: a provisioning read-back printed the webhook token, a reviewer's Tidewave eval the API key. I'd keep keys out of agents' reach.

### D14. Let the AI draft a skill map for any field, checked by code and reviewed by the learner

- **When:** day 3
- **Area:** agent feature
- **Context:** the catalog only knows software skills, but going beyond your stack can mean another field altogether; a model can draft that field's map in seconds, but its answer can loop, run long or misjudge the hours.
- **Options considered:** hand-curated packs; LLM-only output used directly; an LLM draft validated (size, acyclic, hours range) and edited before it joins the planner.
- **Choice:** a `Pack` embedded schema of up to 15 rows (name, level 1–4, beginner hours, prerequisites by stable row id, AI or learner origin) whose changeset caps the size, rejects duplicate names and loops (naming the skills), keeps hours inside the level's range and drops unknown prerequisites; hours become complexity as hours over the level's band total (2, 10, 30 or 70 h), clamped to 0.3–1.6, so the pack runs through the same estimator, planner and paces; the learner edits the draft with a live preview, and "Make it my goal" saves it as custom skills and a goal; a failed draft leaves a blank map to build by hand, software experience doesn't scale a map's hours, and a map's path keeps only its own done steps.
- **Why:** code catches what the model gets wrong in shape, the learner catches what it gets wrong in substance, and one pipeline means no second planner. Trade-off: nothing transfers from the learner's stack into a new field yet, so a pack's estimates start from zero.
- **Agent's role:** I picked "make it my goal" over preview-only, and chose to drop another goal's done steps when switching to or from a map; the agent designed the schema, the validation and the hours→complexity mapping, and its reviewers drove the page's fixes (confirm before redrafting, no experience discount, two-line graph labels).
- **Commits:** `4857a6c`, `30a9ca0`, `1c0444b`, `40c9748`, `130986a`, `749fe8f`, `a7b9694`, `f7b19ef`, `2ee8849`, `a09f052`, `6f6699e`, `2f0384d`, `0cb3a01`, `3e84db2`, `6c383fb`, `2ae508f`, `a5db4c0`, `5bf6047`, `43a643d`
- **Looking back:** Code checking shape and the learner checking substance worked; a live draft took about 7 s through the same planner. The gap is transfer: nothing from a learner's stack carries into a new field. Next I'd let the model propose affinities, validated like the rest.

### D15. Make the demo video with agents: a scripted Playwright take, a cloned voice and a Remotion edit

- **When:** day 4
- **Area:** demo video
- **Context:** judges watch the video first, and its first criterion is that it shows all five core capabilities working; the kit's rule is "up to 3 minutes, screen recording only". The PRD had planned a manual take with my own voice.
- **Options considered:** a manual take (QuickTime) with a live voiceover; Claude driving the browser live while the screen is recorded; a deterministic Playwright director script with an ElevenLabs voice (stock, or my clone), edited in Remotion.
- **Choice:** a TypeScript Playwright director drives headless Chromium through the script's beats, capturing 1600x900 frames over CDP (a spike found the screencast ignores the device scale) and logging a timeline of mouse moves, clicks, anchors, holds and the cut AI waits; the voiceover is my cloned voice (ElevenLabs Instant Voice Clone) with the key only in the macOS Keychain; a pure edit-list builder fits the footage to the voice; Remotion renders it inset on a canvas in uform's tokens with a drawn cursor, hand-placed zooms, C1-C5 labels and captions; screen footage only, no title cards; the manual take stays as the fallback, with go/no-go at Tue 13:00 and 16:00 EET.
- **Why:** a scripted take reruns identically, and the edit removes the LLM waits without talking over them; a stock voice reads as generated and the script is in first person; the tooling is TypeScript, my home stack. Trade-off: a day of tooling on the last full day, and a cloned voice to disclose (the README will say so).
- **Agent's role:** I had the idea of making the video with agents and an ElevenLabs voiceover, and chose the cloned voice over a stock one, footage only, and a scripted director over live driving; the agent proposed the pipeline (CDP capture, the timeline, the edit list, Remotion) and the Keychain-only key; a fresh plan-review subagent found that the C5 readiness sheet is modal (Escape before Chaos), that an avfoundation fallback can't fit the 1440x932-point screen, and that the edit list must trim holds, not only freeze; the agent also found that the leak check's generic token rule misses an ElevenLabs key (lowercase hex) and added a rule.
- **Commits:** `48270da`, `c34ccd8`, `6baf9d1`, `f68f12a`, `61d0449`, `42784a7`, `dbd4039`, `646229d`, `fc28524`, `8fc5447`, `5fc63bf`, `50af17f`, `8d7aec8`, `b6c37cf`, `e7abc21`, `c97b441`
- **Looking back:** Same call: the scripted take reran identically, and the video was up on day 4, before the manual fallback's go/no-go. Two costs came late: voicing a whole beat per request ran lines together, so 18 of 32 clips carried a neighbour's sound, and one cut held 52 s of frozen frames. I'd voice line by line and time the script against the footage first.

## Anything else

- **Coarse estimates:** level bands with a transfer discount capped at 60%, tuned on one persona and never calibrated against logged study time. **Skill maps start from zero:** nothing transfers from a learner's stack into a drafted field, and the three newest call kinds are tested only against hand-written fixtures. **Dates:** no stored time zone; "today" is the browser's date, calendar events use floating time, and the shared daily AI budget resets at midnight UTC. **Five-day shortcuts:** light theme only; browser checks are manual (qa-verifier at gates); rate limits are in-memory counters on one node; guests lose their path after seven days unless they add an email. **Next:** transfer into skill maps, spaced review that brings finished steps back for a readiness re-check, calendar sync instead of a one-off .ics, and bands calibrated from logged sessions.
