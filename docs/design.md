# uform design system

The locked system, set by a full Hallmark redesign (M3.5, decision D9) and revised in D12 (a serif wordmark with a full stop, readings in the grotesk). Every screen and every later task reads this first. Change it on purpose: this file is the rule.

- The tokens live in `assets/css/app.css` (`@theme`), and that file is the source of truth for every value. The app is light only: there is no dark theme and no theme switch.
- The components live in `lib/uform_web/components/` (`core_components.ex`, `uform_components.ex`, `path_components.ex`, `graph_components.ex`, `layouts.ex`), and every state is shown at `/dev/styleguide` (dev only).
- `test/uform_web/design_tokens_test.exs` checks every text and fill pair below, and that no dark theme creeps back.

## System

- **Genre:** modern-minimal (a developer tool).
- **Theme:** Console, Hallmark deal 1/3 (seed `planner-turns-developer-skills-81ee·14f06055·2026-12-05·r0`), in its `paper` colourway only. The app is light only, by the user's call under D9: `color-scheme: light` on `:root`, one `theme-color`, no `[data-theme]` block and no `dark:` variant.
- **Shapes:** `/` is a page: Bento Grid (draw 04fa22), a Settled hero, a slab nav and a statement footer. Every other route is an app screen.
- **Axes:** dark/grotesk-sans/chromatic-amber (as dealt), posture restrained, modes light.

## Direction

uform is an instrument kept by a careful person. The ground is neutral, so the two meanings sit on it at equal weight, and nothing glows. It is not a neon terminal or a glass dashboard.

- **Two meanings, never swapped:**
  - **Amber is the person:**
    - the one primary action, the current step, today and the current selection;
    - the skill a saving came from;
    - the "u" of the wordmark;
    - the time already studied, in a bar (bright amber, `sun`).
  - **Cool is the instrument:** what the planner measured or wrote, such as an estimate, a version, the time saved by transfer, and coach output.
  - **Ok and danger** are for status and diffs only: done, an added row, a removed row, a destructive action, an error.
  - Never a third signal, and never an amber reading or a cool deviation.
- **Type:**
  - **Host Grotesk** for everything a person reads: 400 for running text, 500 for heads, labels, buttons and tabs. Never 600 or 700, and no italic.
  - **Readings** (what the planner measured: hours, percentages, step numbers, versions, and dates inside data) are Host Grotesk 500 with `tabular-nums`, set by `reading/1`. A duration's unit is quieter than its figure (see Type below). Never invent a reading by hand: call `<.reading>`. The one exception is a step's number inside its marker chip (`step_card`, Profile's steps, the landing hero), which the chip sets itself at 500 with `tabular-nums`.
  - **Newsreader** 500 (`font-brand`) is the wordmark's face and nothing else's (see Brand).
  - **Atkinson Hyperlegible Mono** (`font-mono`) is for code only: a `<code>` span, a diff's +/− column.
  - That's two weights in running use, plus the wordmark's face.
- **Surfaces:**
  - A panel is `bg-surface` inside a 1px `border-line` at `rounded-card`.
  - Panels that sit together are one surface divided by 1px lines; never a card inside a card.
  - The deepest step, `bg-sunk`, holds inputs, a changed row and code. A bar's track is `line` grey (see the signature).
  - No shadow under a panel, and no gradient, texture or glow. Only floating things (sheets, menus, toasts) take `shadow-float`.
- **The signature: the transfer reading** (`estimate_bar/1` and the step rows).
  - The struck baseline sits beside the real estimate, both readings. The skill that saved the time is named in amber ("from React.js"). The part of the bar that transfer saves is hatched in cool (`.hatch-saved`); what years of experience take off stays plain track, and the experience factor is stated once per list, never on every row.
  - The bar's track is `line` grey, so it shows on `surface` and on the current row's `sun-soft`. Time already studied runs in `sun` from the start of the cool fill, with a 2px `surface` seam before the cool, so the person's time and the instrument's never read as one dark run. Bars that compare start at zero on one edge.
  - Use it wherever a duration is explained. Don't invent other decorative graphics.
- **Motion:**
  - Motion answers an action: a value changes when its source does, over `duration-(--motion-base)` on `ease-out-soft`.
  - No reveal on load, no hover lift and no parallax.
  - Reduced motion zeroes every duration.
- **Voice:** a lab notebook. A number carries its unit and, where it matters, its date ("6.4 h", "finish Thu 20 May 2027").

## Tokens (Tailwind utilities)

Tailwind's default palette is off (`--color-*: initial`): only these colours exist, so `bg-gray-100` silently renders nothing. Colours are hex. Never hard-code a colour, and never add a `dark:` variant: there is one theme.

| Role | Utilities | Use |
|---|---|---|
| Page and surfaces | `bg-canvas`, `bg-surface`, `bg-sunk` | the ground; panels and sheets; wells, inputs, a changed row |
| Lines | `border-line`, `border-line-strong` | hairlines between and around panels; control edges (3:1) |
| Text | `text-ink`, `text-ink-muted`, `text-ink-faint` | heads and running text; secondary text and ledes; hints, placeholders, struck baselines |
| Primary (amber, the person) | `bg-primary text-primary-ink`, `hover:bg-primary-hover`, `bg-primary-soft text-primary-soft-ink`, `text-primary` | the one primary action, links, the focus ring, the wordmark's u |
| Now (bright amber) | `bg-sun text-sun-ink`, `bg-sun-soft text-sun-soft-ink` | today, the current step's marker and its row, the selection (amber text on `primary-soft` is 4.41:1, on `sun-soft` 4.55:1) |
| **Cool** (new, the instrument) | `text-cool`, `bg-cool-soft text-cool-soft-ink`, `.hatch-saved` | readings, versions, time saved by transfer, a version picker's chosen chip |
| **Ok** (new) | `text-ok`, `bg-ok-soft text-ok-soft-ink` | done, a diff's added row |
| Danger | `bg-danger text-danger-ink`, `hover:bg-danger-hover`, `bg-danger-soft text-danger-soft-ink`, `text-danger` | destructive actions, errors, a diff's removed row |
| Over budget | `bg-warn-soft text-warn-soft-ink` | over the deadline: an amber deviation |
| Coach / LLM | `bg-ai-soft text-ai-soft-ink`, `border-ai-soft-ink/20` | coach output; the same cool tint, since the coach is an instrument. A hairline between two zones on the tint is its own ink at 20%, as a chip's edge: it reads like `line` on `surface` (1.37:1 against 1.34:1), where `line` on the tint all but vanishes (1.17:1) |
| **Shade** (new) | inside `shadow-float` only | the colour of a floating shadow, never text. Near-black, so a shadow reads as depth, never as a tint |

**Pairs** (each passes WCAG 2.2 AA, checked by the token test):
- `ink`, `ink-muted` and `ink-faint` on `canvas`, `surface` and `sunk`;
- `primary`, `cool`, `ok` and `danger` as text on `canvas` and `surface`;
- every `X-ink` on `X` (and on `X-hover`);
- every `X-soft-ink` on `X-soft`;
- `line-strong` on `surface`, `canvas` and `sunk` at 3:1 (a control edge, an input on its well).

**Departures from Console's own values:**
- Console's light colourway gives only the ground, ink, amber and cool. The other light tokens are derived on the same hues, and the light amber fill takes a near-white `primary-ink`, because dark ink on it is only 3.6:1.
- Console sets readings in Atkinson Hyperlegible Mono. uform sets them in Host Grotesk 500 with tabular figures (D12, the user's call: the mono's "h" read clunky on every screen). The faces in running use stay at two plus the wordmark's (Hallmark gate 37, F13).

**Type:**
- `font-sans` and `font-display` are both Host Grotesk; `font-brand` is Newsreader (the wordmark's only); `font-mono` is Atkinson Hyperlegible Mono (code only). All are self-hosted, latin subset, SIL OFL; the licences sit beside them in `priv/static/fonts/`.
- `tracking-display` (−0.03em) is for heads and display readings; `tracking-wordmark` (−0.01em) is the wordmark's only.
- **A reading** (`reading/1`, `uform_components.ex`) is Host Grotesk 500 with `tabular-nums`; its digits are equal width (650 units), so a column of readings lines up. A duration's unit (`.reading-unit` in `app.css`) is quieter: at 400, in `ink-faint`, after a no-break space set inside it, so "28.7 h" sits close and never breaks. Its size is `max(0.68em, min(1em, text-sm))`: in a sentence or a row (up to `text-sm`) it keeps the text's size, so "20 min" reads as words, and above that it shrinks, never under `text-sm`, to two thirds of a display figure. `unit_class` restyles it, and a size utility there replaces its size: the landing hero's 80px "6.4 h" halves its unit, which would otherwise read as a second word. A figure that arrives as parts (`Format.duration_parts/2`, `Format.signed_duration_parts/1`, or a phrase part `{{"−7.2", "h"}, :figure}`) takes `text` and `unit` and gets the same unit. Only durations' units ("h", "min") are set apart: "11 days" stays one run of text. Screen readers read one plain copy ("28.7 h", `UformWeb.Format`'s plain space, which the app's tests and copy rely on); the styled runs are `aria-hidden`. Every reading carries `data-reading`, the hook tests use.
- **A struck baseline** (`struck/1`, `.reading-struck`, hook `data-struck`) is one 1px line in the reading's colour drawn through the middle of the figures; its unit keeps the figure's size, so the line crosses the "h" through its legs (a smaller "h" met it at the shoulder and read as "ħ"; a `line-through` sat at the unit's own height and read as an underline). Where backgrounds don't paint (forced colours, print) it falls back to a `line-through`.
- Text that holds a duration outside a reading ("under 30 min" in a skipped step's reason) joins figure and unit with a no-break space, so the unit never wraps away.
- The scale runs at a ratio of 1.2: `text-xs` 12, `sm` 14, `base` 16, `lg` 19, `xl` 23, `2xl` 28, `3xl` 33.
- App screens stop at `3xl`. `text-4xl` (section, fluid to 56) and `text-5xl` (display, fluid to 80, where the hero head keeps "starting over." on one line) are the landing page's only.

**Radius, one per nesting level:** `rounded-chip` 4 (new: tags and chips), `rounded-control` 6 (buttons, inputs), `rounded-card` 10 (panels), `rounded-sheet` 12 (floating sheets). No `rounded-full` on a status label.

**Elevation:** `shadow-selected` is a second, inner pixel of `primary` on a chosen option's edge (pace, level, day). `shadow-float` is a hairline ring plus a soft drop in `shade`, for sheets, menus, toasts and Profile's save row while it has unsaved changes (it floats over the form once stuck). Nothing else casts a shadow.

**Breakpoint:** `shell:` (60rem, `--breakpoint-shell`) is where the bottom tab bar gives way to the top bar's section tabs.

**Motion:** `--motion-fast` 120ms, `--motion-base` 220ms, `--motion-slow` 320ms; `ease-out-soft` cubic-bezier(0.16, 1, 0.3, 1); `ease-in-soft` for exits.

## Brand

The name is a sentence, "u form": you form. The wordmark says it with colour alone.

**The fixed points:**
- The wordmark is "uform." in live text, in `font-brand` (Newsreader), one weight (500).
- Only the first "u" is in `text-primary`; "form" and the full stop are in `text-ink`.
- There is never a tile or box around the "u".

**The wordmark** is `UformWeb.Layouts.wordmark/1` (D12):
- **Type:** Newsreader 500 at `text-2xl` (27.6px) in the top bar, `leading-none`. Newsreader's x-height is 0.426em against Host Grotesk's 0.496em, so 27.6px matches the old 23px grotesk wordmark's x-height. The face sits beside the app's grotesk as the brand's own voice (Hallmark `fonts.md` § The wordmark: the outlier's one role).
- **The file:** `priv/static/fonts/newsreader-latin-500.woff2`, Google Fonts' Newsreader at wght 500, instanced at its 28 optical size (the top bar's) and subset to Latin-1 and the curly quotes, dashes and ellipsis (20 KB). The root layout preloads it, so the bar never flashes a fallback.
- **Tracking:** −0.01em, the `tracking-wordmark` token (`--tracking-wordmark` in `app.css`), which holds the word together without the f's hook touching the o.
- **Colour:** the u is amber #a15c00 (`primary`); "form" and the stop are ink #17130f (`ink`).
- **Spacing:** the font's own. There is no manual kern at the u→f seam. The face's one kern in the word, f→o −48 units (of 2000), stays on.
- **The full stop:** the name is a sentence, "u form": you form. The ink stop ends it. It is ink, never amber: an amber stop would be a second amber mark beside the u and split the one signal. It is `aria-hidden`, so it isn't read as "uform dot".
- **Nothing else sets the u apart:** no tile, box, gap, second weight or `sr-only` copy.
- **Accessible name:** the spans sit inline with no whitespace between them, and the stop is hidden, so a link around the wordmark is named "uform". A flex row would read as "u form".
- **Size:** `class` is the size. It defaults to `text-2xl` (the top bar), and a caller's size replaces the default rather than competing with it (`<.wordmark class="text-3xl" />`).
- **The home link** around it carries `px-1.5 py-1` with a matching negative margin, so the focus ring clears the glyphs without moving the word.

**Usage:**
- **Live or outlined:** use the live wordmark in the app. Use the outlined `priv/static/images/logo.svg` where the face can't load (the README, a social card, slides). Never set the name by hand in a template: call `<.wordmark />`.
- **Spelling:** always lowercase: "uform", never "Uform" or "UForm". In running text the name is plain ink, with no stop; the amber u and the stop belong to the wordmark only.
- **Clear space:** at least the u's x-height on every side.
- **Minimum size:** `text-base` (16px).
- **Grounds:** canvas, surface or the ink tile only. Never on a photo or a colour fill.
- **Never:** recolour the u to cool, ok or danger; outline it; animate it.

**The favicon** is the u alone, outlined from Newsreader, on an ink tile:
- **The files:** `priv/static/favicon.svg`, `favicon.ico` and `apple-touch-icon.png`.
- **Colours:** the u is bright amber #f7b83d (`sun`), because `primary` is too dim on near-black. The tile is ink #17130f (`ink`), 32 units square, radius 6. The tile carries its own ground, so the icon reads on a light browser tab strip and a dark one.
- **Size:** the font's x-height (the x's flat top) is 20 of 32, so the serif u reads at 16px.
- **Position:** its ink centred across. Its x-height top sits at y 5.5, half a unit above the geometric centre, because a u's open top reads lighter than its bowl.
- **`favicon.ico`:** the SVG at 32px as PNG data, with transparent corners.
- **`apple-touch-icon.png`:** 180px, full bleed. iOS rounds the corners itself, and it would turn a transparent corner black.
- **`theme-color`:** one meta, the canvas #faf8f4. The app is light only.

**The outline recipe.** Rerun it when the face, the weight, the tracking or a colour changes:
1. **Instance the face:** fontTools 4.60 with brotli reads the woff2 directly. Start from Google Fonts' Newsreader latin woff2 at wght 500 (`css2?family=Newsreader:opsz,wght@6..72,500`), which keeps the opsz axis, and run `instantiateVariableFont(font, {"opsz": 72})` for the logo (it is shown large) and `{"opsz": 28}` for the favicon's u (the live wordmark's instance, sturdier small).
2. **Lay out u, f, o, r, m and the stop:**
   - Advance each glyph by its `hmtx` width.
   - Subtract 20 units of tracking after each glyph (−0.01em at 2000 units per em).
   - Add the GPOS `kern` pair values (only f→o, −48).
3. **Draw `logo.svg`:**
   - Draw each glyph with `SVGPathPen` through a `TransformPen` of `(1, 0, 0, -1, x − x0, y1)`, which flips y and shifts the word to its ink box.
   - Crop the `viewBox` to the ink (6004 × 1516) and give it a nominal size of the word set at 64px.
   - Make two paths: `.u` filled #a15c00 and `.form` (with the stop) filled #17130f.
   - For dark viewers outside the app (a README in a dark GitHub), a `prefers-color-scheme: dark` style swaps them to #f7b83d and #eceff2, so the ink "form" doesn't vanish. The app itself is light only.
   - Add `role="img"` and a `<title>uform</title>`.
4. **Draw `favicon.svg`:** scale the u by 20 over the x's top (887 at opsz 28), centre its ink across, and put the x-height at y 5.5. Behind it goes a `rect` of 32 × 32 with `rx` 6.
5. **Check:** `grep -E "<text|font"` finds nothing in either SVG.
6. **Rasterise** with headless Chrome at a device scale of 1 (puppeteer-core, or Chrome's own `--headless=new --screenshot --force-device-scale-factor=1`):
   - `favicon.ico`: the SVG on a transparent 32 × 32 page (`omitBackground`, or `--default-background-color=00000000`).
   - `apple-touch-icon.png`: the SVG on a 180 × 180 page with an ink background.

## Components

Every public component keeps its name, attrs, slots and values; new attrs default to the old behaviour. Task 4 restyled their markup onto this system.

**Controls**, with all eight states: default, hover, `:focus-visible`, active, disabled, loading (the `phx-*-loading` variants), error and success.

- **States, the shared recipe:**
  - Hover darkens a fill or an edge; never a lift or a scale.
  - Active: `.press` (in `app.css`) sinks a control 1px while it's held, never while disabled. Labels that wrap a native input use `active:translate-y-px`.
  - Focus: the one global ring (2px `primary`, offset 2px), instant. Full-height nav links, menu rows and inputs draw it inset (`-outline-offset-*`). Never `transition-colors` on a focusable element, because it animates the ring's colour: list the properties.
  - Disabled: the native attribute, `opacity-55` and `cursor-not-allowed`, all three.
  - Loading reads as loading, not as disabled: a button keeps its full colour, takes a progress cursor and shows a turning arrow (`spinner/1`) before its label (`phx-click-loading:`, or the button that submits a form, type written or not, under `phx-submit-loading`: LiveView marks only the submitter); `remove_button` swaps its cross for the arrow. `app.js` mirrors the loading classes onto `aria-busy`, for a submit button only.
  - Error: a field gets `aria-invalid`, which turns its edge and ring `danger` (an `aria-invalid:` variant, so it outranks the base edge and its hover), and `aria-describedby` points at `error/1`'s message, which says what to fix. Success is the toast or flash that repeats the verb.
  - Motion in JS commands (menu, sheet, `show/2`, `hide/2`) uses the tokens: `duration-(--motion-fast)` or `duration-(--motion-base)` with `CoreComponents.motion_ms/1` as the `time`, so reduced motion zeroes them too.
  - A sheet remembers what had focus when it opens (`show_sheet/2` pushes `:focus`) and returns focus there when it closes, whether a click or the server opened it.
- **Buttons:**
  - Primary: `bg-primary text-primary-ink`, 500, `rounded-control`. `sm` 32px, `md` 40px, `lg` 48px (the landing page's); `sm` and `md` grow to 44px below `sm`.
  - Secondary: a 1px `border-line-strong` on `bg-surface`, with the same radius and height.
  - Ghost: text only, on a transparent 1px edge. Danger: `bg-danger text-danger-ink`.
  - Every variant keeps a 1px border, so all four are the same size.
  - One primary per screen.
- **Inputs:** `bg-sunk` inside a 1px `border-line-strong` at `rounded-control`, 40px beside a 40px button (44px and 16px text on phones), with the placeholder in `ink-faint`. The edge never changes width: hover darkens it to `ink-faint`, focus draws the ring inset and lifts the well to `bg-surface`. A select drops the browser's arrow for the header chips' chevron (`hero-chevron-down-mini` in `ink-muted`), 12px in like its text; a date field's calendar button is the solid mini calendar in the same ink (a mask in `app.css`).
- **Chosen options** (pace, level, day): a `line-strong` edge at rest; chosen takes `border-primary`, `bg-sun-soft text-sun-soft-ink` and `shadow-selected`, so the choice reads by its edge as well as its colour. A chosen day also shows a check.
- **Chips and tags:** the label face, a step smaller, sentence case, inside a 1px line (the tone's own ink at 20%) at `rounded-chip`, tinted by meaning (`primary-soft`, `cool-soft`, `ok-soft`, `danger-soft`, `warn-soft`). A chip carries state only.
- **Links:** `.link` (in `app.css`): `text-primary`, underlined in `line-strong`; the line turns amber on hover.

From `core_components.ex`:
- `flash`;
- `button` (`variant` primary | secondary | ghost | danger, `size` sm | md | lg, appends `class`) and `spinner` (its turning arrow);
- `text_link` (the `.link` with a 44px target on phones; `class` appends a size or margin);
- `input` (all types, plus `hint`; `inline_errors={false}` leaves any type's messages to the caller, which renders them with the ids the field points at, `error_id/2`, as Profile does under a whole skill row);
- `error` and `error_id/2` (the one format of an error's id, `"<field id>-error-<n>"`);
- `header` (title, `subtitle`, `actions`);
- `table`, `list` and `icon`.

From `uform_components.ex` and `path_components.ex`:

| Component | Use it for |
|---|---|
| `panel` | A block of content. `tone="today"` marks the one thing to do now (amber); `tone="sunk"` for secondary content. |
| `tag` | Small status labels: `neutral`, `primary`, `sun`, `warn`, `danger`, `ai`, and (new) `ok` (done, fits) and `cool` (a reading). |
| `reading` | Any measured value in running text or a column: a duration (`minutes`, as `Format.duration` writes it, or `fixed` for one decimal on every hour), a duration in parts (`text` and `unit`) or other `text` (a date, "3 of 9"), in Host Grotesk 500 with tabular figures; a duration's unit quieter after a no-break space (see Type). `data-reading` marks it for tests. Screen readers read one plain copy (`sr-only`) and skip the styled runs (`aria-hidden`); a sentence that gives itself one plain copy passes `sr={false}` to the readings inside it. |
| `experience_note` | What years of experience do to every estimate ("−10% for experience"), said once for a list. |
| `stat` | A figure and its label as one term of a `<dl>`: the label first, the figure under it (a `reading` in the slot), an optional `detail` line and an `extra` slot (a progress bar). Progress sets three in one ruled strip, never as cards. |
| `field` | A fieldset around a custom control (level picker, day picker). |
| `level_picker`, `level_bars`, `level_change` | Skill levels 0–4 (none, aware, working, proficient, expert). The picker and `day_picker` take the error state like an input: a used field with errors marks the group (or each day) `aria-invalid`, edges every option in danger and points `aria-describedby` at the message under them. `size="compact"` is the dense row's picker: the word alone on a 32 px chip (44 px on phones), each as wide as its word plus an equal share. `day_picker` lays the week out in seven equal columns. |
| `skill_chip`, `origin_tag`, `remove_button` | Skills: `known`, `gap`, `excluded`; origin `:added` shows "Added" (to the kit graph), `:user` "Custom". Gaps leaves `:added` out: beside the verbs Add and Remove it reads as "you added this", and a learner can't act on it. |
| `estimate_bar` | Any explained duration: the signature (see Direction). A `line` track (`data-track`), the time studied in `sun` with a seam before the cool estimate, the transfer's saving hatched. In a column of rows (Path, Gaps), `scale_minutes`, the list's longest `bar_track/3` (`bar_scale/1`), makes each bar its step's share of the longest, track and hatch inside it, every bar starting at zero on the column's left edge, so the column reads as where the hours go. |
| `struck`, `transfer_phrase`, `why_skipped` | The signature's parts, for a row that lays them out itself (Gaps, the landing page): the struck baseline as a reading, one line through its figures (`.reading-struck`; "instead of 14 h"; `fixed` and a size class for the landing hero); the transfer, its saving in cool inside the amber phrase ("−13% from Docker"); a skipped step's reason from `PlanText.skipped_reason_parts/2`, a transfer kept in those colours. `step_card` uses the same. |
| `step_card`, `path_step` | A path step as a row of the record: from `sm` its hours sit in a right-hand column of one width (8rem) down the list, everything in it starting on its left edge: the reading and its struck baseline, what it's left of, a small bar from zero, and the row's actions right under the bar (so they never drop with a transfer line or reasons beside them); a list reads as a ledger. The width is `--hours-col` (`app.css`), which Gaps' rows share. On phones the hours run under the name and the actions sit right under the bar there too, before the transfer line and the disclosures; in the markup the actions come before the disclosures, so Tab follows the eye. `:current` (bright-amber marker; as a row, the caller tints it `bg-sun-soft`), `:pending`, `:done` (ok check; reading kept, no bar, note or reasons), `:skipped` (no level change, reading or bar; it says why, from `skip_reason`, which `path_step` fills from `PlanText.skipped_reason_parts/2`, and keeps its transfer note), with an `actions` slot; `scale_minutes` passes a list's bar scale to a row's bar. `frame={false}` draws it as a row inside a surface that already frames it; `lead` is a screen's one lead step (Today), its hours at display size; `fold` keeps a long list a ledger: the note and reasons behind a "Why this step" disclosure (a button with `aria-expanded`, named with its step for screen readers) and the actions under the hours column. |
| `progress_bar`, `budget_meter` | Steps done; the finish date against the deadline (fits / over by N days). Over, the overrun past the deadline is `sun` beside the cool (a dark brown read as the same dark run), the deadline is labelled under its tick and the right end with the finish date. The meter's tags stay lower case ("over by 8 days", "fits, …", "no deadline"): tests pin them. |
| `segmented` | The pace switcher (Sprint / Steady / Gentle with finish dates); on phones the options stack as rows so a full date fits. `size={:sm}` is a compact switch for short labels with no detail (Gaps' List / Graph, in the header's actions): one row of equal options, 32 px like a small button and 44 px on phones, so it never outweighs the screen's primary action. |
| `timeline` | Versions or steps in order: a trail on one 1px spine. Steps take chip nodes (`:done`, `:current`, `:pending`, `:skipped`); versions take points on an unbroken spine (`:active`, the version in force, a solid cool square; `:superseded`, a smaller solid `line-strong` square: filled means past, and never hollow, which reads as an unchecked box), so a version trail reads as a log, not a checklist. One kind per timeline. |
| `diff_list` | A replan diff (the stored path `diff` map), set like a code diff: the change in hours and finish date as one line of readings ("−13.6 h of study, finish 16 days sooner"; no chips); with no step changes it says "Same steps in the same order", adding "their estimates changed" when the hours moved anyway, then each group's rows as one block as wide as its longest row: added on `ok-soft` with a "+", removed on `danger-soft` with a "−", moved on `sunk` under "Moved in the order" (the stored diff keeps a moved step's level, not its old place). |
| `ai_badge` | Where coach text came from: `:ai`, `:cached`, `:fallback` (with reason), `:loading` (M4). |
| `session_card` | One session of Today's current step, a zone on the coach's tint. The topic's title leads, its `ai_badge` at the row's end (wrapping under it on its left edge when there's no room); under it one quieter sentence places the session, its figures readings ("Session 2 of 7 on topic 3 of 12, for practice.", the kind in words: "to try it out", "for practice", "to put it to use"). Then the idea as the lede at `text-base`, unlabelled, and the only two labelled blocks, `mt-4` apart: "Your task" (with a `coach_link` to the docs when the allow-list passes it) and "Quick check". The choices stack in one column held to the 60ch measure, each a control on `surface` whose edge darkens to `ink-faint` on hover; once picked the right answer is filled `ok-soft` with its check (whoever picked it), a wrong pick keeps `surface` with a `danger` edge and a cross, and the rest drop to plain `ink-muted` text on the tint, so nothing still looks pressable. The result line is a status region that takes focus (the global ring drawn inset) and, after a pick, ends with the topic's tally as its own sentence ("That's 2 of 3 right in this topic."); nothing sits beside "Quick check". `actions` (Today's Log) close the card, after the check or the standard session's write-it-down line, so the notice that answers them follows the card. Loading draws the card's shape, its actions kept at its foot. |
| `coach_notes` | The coach's transfer notes for a step, a zone on the coach's tint. Compact (Path): the badge and Ask again on one row, the suggestion, the micro-task and the first carry-over, the rest behind "More from the coach". `reference` (Today, under the session card, behind a `border-ai-soft-ink/20` hairline): the badge, the "Reference" toggle and "Ask for new notes" on one row, the suggestion in view, everything else behind "Reference"; notes with no suggestion and nothing behind it render nothing at all. One AI-off chip per panel: when the card's badge already says the AI is off, `ai_off_shown` leaves out a notes badge that would say it again. |
| `coach_link` | A link out from coach text (a card's docs page, the coach notes' links): the tint's own ink, underlined at 40% (full on hover), the opens-elsewhere mark and an "opens in a new tab" note for screen readers, 44 px tall on phones. |
| `sheet`, `show_sheet/2`, `hide_sheet/2` | Modal dialogs: a bottom sheet on phones. Render with `:if` plus `show`, and close with `on_cancel`. A sheet sits above the flash toasts (z 60 to their 50); its focus trap's own box never scrolls (an inner box does, out of the tab order), so focus stays where `show_sheet` put it. Its `actions` render at the end of its content, so a confirmation's first action, the safe one, takes focus; on phones they stack in DOM order. The control that opens a sheet doesn't push focus itself: `show_sheet` remembers it, once. |
| `toast` | An in-page confirmation (flash uses the same look). `inset` draws it as a panel's last zone, under the controls that caused it, so it never pushes them away. It is a live region; `live={false}` drops the role for a screen that announces once itself (Today: a status region on the page from the first render, or the Undo that focus moves to, which points at the text). |
| `skeleton`, `skeleton_rows`, `empty_state` | Async loading (`skeleton_rows` draws a ledger's rows in their loaded shape: marker, text lines, hours or date column); nothing yet (an unfilled frame, the icon beside the title, with the one action that fixes it). |

**Graph** (`graph_components.ex`): `skill_graph` draws a `UformWeb.GraphLayout` as server-rendered SVG, prerequisites on the left (Gaps' graph view, `?view=graph`, behind the compact List / Graph `segmented` in the header's actions, and the skill map preview on `/domain`; `UformWeb.SkillGraph` builds the nodes from Gaps' lists or from a skill map, where a skill nothing builds on takes the goal's tone). `graph_figure` sets it in the column at the column's width with the scroll caption, so both screens share them. An empty layout draws nothing, neither the graph nor its figure: never a "0 skills" image.
- **Size:** the SVG keeps its natural pixel size (nodes `GraphLayout.node_size/1`, 176 × 48, or 176 × 64 with two label lines); it never scales its text down. In `graph_figure` its panel takes the column's width and nothing overhangs the column, so four columns show whole from `lg` (856 px of graph and 42 px of panel padding and border; below `lg` the page holds to 48rem). Where it can't fit it scrolls sideways inside an `overflow-x-auto` box, and a caption over the panel says "Scroll sideways to see all N columns." It shows where that count of columns first fits, with about 17 px to spare for a classic scrollbar: from two columns below `sm`, three below 46.25rem, four below `lg`, and five from `lg`, since the column stops at 61rem (responsive classes, no JS).
- **Accessibility:** the scrolling box is a region named "Skill graph, scrolls sideways" that takes focus (`tabindex="0"`), so a keyboard can scroll it, and draws the global ring. The SVG is one `role="img"`, named by its `<title>` (`label`, which never repeats the section's head) and described by its `<desc>` ("15 skills in 4 columns, prerequisites on the left"). An `sr-only` list after it (`<id>-list`) reads each skill: its name, its detail and what it builds on ("Ecto, 23 h, builds on Elixir and SQL").
- **Layout:** an edge that skips columns runs through a free row (a virtual slot) in each column it crosses, so it never passes under a box and reads as a link that isn't there. On ties the goal's skills and gaps sit above known and removed ones, and skills with no edges go last. A removed skill keeps its edges from what it builds on, so it stays right of them.
- **Nodes:** a box at `rx` 6 (the control radius), the name at `text-sm` 500 and the detail at `text-xs` in the list view's words: an estimate through `Format.duration`, or "known", "covered" (the planner skips it) and "removed". A name longer than 20 graphemes is cut to 19 and "…", and the node's `<title>` holds it whole; the text is clipped to the box, so it never spills. Names from outside the catalog run longer, so the skill map preview lays out with `label_lines: 2`: a name wraps on word boundaries into at most two lines of 20 (the second cut the same way), the boxes grow to 64 px, and the lines and the detail sit centred in the box at one 17 px pitch.
- **Tones:**
  - `:goal`: the goal's own skill, a 2px `stroke-primary` edge on `fill-surface` (amber, the person's; the width makes it read by more than colour).
  - `:gap`: a skill to learn first, a 1px `stroke-line-strong` edge on `fill-surface`.
  - `:known`: met or covered, `fill-sunk` inside a `stroke-line` hairline, its text `fill-ink-muted`.
  - `:excluded`: removed, a dashed `stroke-line` edge on `fill-canvas`, its text `fill-ink-faint` and the name struck through, as in the list.
- **Edges:** a curve from a prerequisite's right side to its dependent's left, level through each slot it crosses, `stroke-line-strong`, no fill and no arrowhead (the columns give the direction).
- **Colour:** token utilities only (`fill-*`, `stroke-*`) or `var(--color-…)`, never hex; the `<text>` takes the body face.

`UformWeb.Format` formats durations (`7.5 h`, `45 min`), signed deltas, dates (`Tue 8 Dec`, with the year only when it differs), level names and paces. It's aliased as `Format` in every template.

## Page rules

- **Layout:**
  - Start every LiveView with `<Layouts.app flash={@flash} current_scope={@current_scope} active={:today}>`.
  - `active` highlights the tab.
  - `width` says how much of the column the content takes, always from its left edge: `narrow` (a form) holds it to `max-w-xl`; `default` (an app screen) holds it to `max-w-3xl` below `lg`, so a single column never stretches on a tablet or a half-width window, and takes the whole column from `lg`; `medium` (a screen laid out for one reading column: the skill map) holds it to `max-w-3xl` at every width; `full` (the landing page and the style guide) takes the whole column at every width.
  - **One column for the bar and the page:** the top bar's container is the page's column, `max-w-5xl` on every page, signed in or out (D9, day 3), so the wordmark, the tabs and the page title start on one edge and nothing moves between pages. A `narrow` page (a form: Settings, log in, sign up, confirmation) holds its content to `max-w-xl` from that edge; a form inside a wider page holds itself the same way (the skill map's topic). A figure takes the column's width and scrolls inside its panel past that (Gaps' graph); nothing overhangs the column.
  - **Side columns:** from `lg` a screen that leads with one object puts what supports it beside it with `Layouts.split` (`main` and `aside` slots): the main column takes what's left beside a 20rem aside, 3rem apart, both from the top. Below `lg` they stack, main first, in the page's `max-w-3xl`, as the screens read before the split; main first is also the DOM order, so focus and screen readers follow what's seen. Today: the session, with "Your path" beside it. Path: the steps and Skipped, with "Pace and deadline" (its paces stacked as rows, as on phones) and Export beside them; on phones the pace follows the steps. Gaps' list: "To learn", with "Left out of your path" beside it; "Add a skill" sits in the header's actions beside List / Graph, so it holds one place in both views. Progress isn't a lead and its support: under its figures, "Done so far" and "Versions" sit in two equal columns from `lg`. Profile (a table), the skill map (`/domain`: a form, then the map to check), Settings, the auth pages and the landing page don't split. A screen's loading state draws the same split, so the main column doesn't snap narrower when the data arrives.
- **App screens** (everything but `/`):
  - The shell is the top bar, which collapses to the bottom tab bar under 60rem (`shell:`). There is no sidebar: five destinations.
  - The current tab is marked by more than colour: a 2px `primary` indicator (under the top-bar tab, over the bottom tab) and, in the tab bar, the solid icon.
  - A signed-out page passes `active={:log_in}` or `active={:sign_up}`, so the bar's own Log in or Sign up link takes `aria-current="page"` (ink text, or the sunk fill).
  - Auth and settings: the head is left-aligned. Log in and Sign up hold their forms to `max-w-sm` on the canvas under it; Settings is a section per form (a head, a lede that says what saving does, the form in a panel) in the held `max-w-xl` column. One primary at most: the email link on Log in, Sign up, a guest's Add email; a member's Settings has none, since no one form leads.
  - The account menu is a disclosure (a button with `aria-expanded`, no `aria-haspopup`); Escape closes it and returns focus to the button. A guest's log out ends the demo for good, so it asks first in the `log-out-sheet`.
  - The demo's chaos chip (`UFORM_CHAOS=1`) sits before the account menu and always names the active fault in full beside the tabs: there, the account button folds to its avatar and chevron (its name stays for screen readers), so it still ends on the column's edge. The chip's dropdown fades and slides like the account menu.
  - Profile's edit steps end on one save row, the same element in every state: at rest it says why there is nothing to save beside a quiet, disabled Save (live when saving plans the path); with unsaved changes it says so in a status region, Save turns primary, and the row sticks to the bottom (above the tab bar on phones) as a floating bar, its padding in negative margins so Save never moves. It is `save-row-<step>`, with `data-unsaved` while there are changes.
  - Tables and rows come before cards.
  - Controls are 32 to 40px with a 44px hit target.
  - The accent marks only the primary action, the current selection and state.
  - The screen's one signature object leads.
  - Every region that loads data draws the loading, empty and error states its logic supports.
- **Headings:**
  - One `<.header>` per page, in sentence case.
  - No eyebrow labels, no all-caps or tracked labels, no `→` appended to a button, and no `A · B · C` meta strings.
- **Copy** says what happens:
  - Buttons are verbs ("Mark done", "Add to goal"), and the toast repeats the verb ("Marked done").
  - Errors say what to fix, and an empty state names the one action.
  - The sign-up action is "Sign up" everywhere.
- **Controls:** every interactive element is a real `<button>`, `<a>` or `<input>`, gets an `id` for tests, and shows the global focus ring. Check every page at 375 px; the tab bar sits at the bottom there.
- **Data:**
  - Anything that loads asynchronously shows a `skeleton` until it arrives.
  - Collections (steps, gaps, versions) are plain assigns, not streams: they are small, derived from the plan and reloaded whole.

### Linting with Hallmark

The shorthand: `SLOP` is `node ~/.claude/skills/hallmark/scripts/sloplint.mjs` and `APP(r)` is `http://localhost:4000/dev/sign-in?to=r` (dev only: it signs in a seeded demo guest).

- **The stamp:**
  - `app.css` serves the page and the app screens, so its stamp keeps the page form (`shape: Bento Grid (/)`).
  - Never write `shape: app screen` there: sloplint would read every URL as an app screen.
  - Instead, pass `--scope app` on every run over an app screen. The nine app screens are `/today`, `/path`, `/gaps`, `/profile`, `/progress`, `/domain`, `/users/settings`, `/users/log-in` and `/users/register` (log in and sign up are app screens, ruling R11); only `/` runs in page scope.
  - `/domain` (M5) came after the before record, so a `--kept` sweep leaves it out; lint it on its own: `SLOP assets/css/app.css --genre modern-minimal --render --scope app --url "APP(/domain)"`.
  - `--scope` holds for a whole run, so a run never mixes `/` with an app screen.
- **The page:** `SLOP assets/css/app.css --genre modern-minimal --render --url http://localhost:4000/`
- **An app screen:** `SLOP assets/css/app.css --genre modern-minimal --render --scope app --url "APP(/today)"`
- **The before record:**
  - The record in `.hallmark/before.json` holds all nine routes.
  - It was recorded in this order, because one browser shares its cookies: the signed-out pages must come before the first `APP()` URL signs in.
  - It was recorded in one run, as below. A `--kept` sweep checks the same URLs against it in two runs, because the scope holds for a run: `/` alone in page scope, then the eight app screens with `--scope app`, the signed-out ones first (the second block below).

```
SLOP assets/css/app.css --genre modern-minimal --render --before \
  --url http://localhost:4000/users/log-in --url http://localhost:4000/users/register \
  --url http://localhost:4000/ \
  --url "http://localhost:4000/dev/sign-in?to=/today" --url "http://localhost:4000/dev/sign-in?to=/path" \
  --url "http://localhost:4000/dev/sign-in?to=/gaps" --url "http://localhost:4000/dev/sign-in?to=/profile" \
  --url "http://localhost:4000/dev/sign-in?to=/progress" --url "http://localhost:4000/dev/sign-in?to=/users/settings"
```

```
SLOP assets/css/app.css --genre modern-minimal --render --kept --url http://localhost:4000/
SLOP assets/css/app.css --genre modern-minimal --render --kept --scope app \
  --url http://localhost:4000/users/log-in --url http://localhost:4000/users/register \
  --url "http://localhost:4000/dev/sign-in?to=/today" --url "http://localhost:4000/dev/sign-in?to=/path" \
  --url "http://localhost:4000/dev/sign-in?to=/gaps" --url "http://localhost:4000/dev/sign-in?to=/profile" \
  --url "http://localhost:4000/dev/sign-in?to=/progress" --url "http://localhost:4000/dev/sign-in?to=/users/settings"
```

- **Known false positive:** in dev, Tidewave's toolbar takes the Tab stop after a screen's last control. The toolbar is a shadow root, 0 px tall, appended to `<body>`, and the stop is its own Sign in button, which is visible and has a ring. Sloplint reads the zero-height host and reports its parent instead, as `26a` "nothing shows keyboard focus on body.min-h-dvh "Skip to content…"". The finding only shows on a screen with fewer than 16 Tab stops, because the focus pass presses Tab 16 times: `/today` and `/progress` for a fresh demo guest, but not `/path`. The toolbar isn't in production builds (`{:tidewave, only: :dev}`).

- **Where things are:** screenshots go to `.hallmark/shots/` and `.hallmark/before/`, which Hallmark's own `.hallmark/.gitignore` keeps out of git.
