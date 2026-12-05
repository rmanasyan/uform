# uform design system

The reference for anyone building a screen. The tokens live in `assets/css/app.css`, the components in `lib/uform_web/components/` (`core_components.ex`, `uform_components.ex`, `layouts.ex`), and every state is shown at `/dev/styleguide` (dev only). Decision D9.

## Direction

uform is a personal trainer for skills: calm, focused, and honest about hours and dates. A developer opens it before standup to do one 20-minute session.

- **Palette:** cool morning mist for the page, spruce for ink and actions, sunrise yellow for *now* and for *time saved*. Rose is only for destructive actions, amber only for over budget, indigo only for coach (LLM) output.
- **Type:** the system sans for reading; **Geologica** (self-hosted, SIL OFL, `priv/static/fonts/`) for headings and every number (`font-display`, plus `tabular-nums` for figures).
- **The one bold element:** `estimate_bar/1`. The track is a step's baseline time, the solid fill its real estimate, and the hatched part the time known skills save. Use it wherever a duration is explained. Don't invent other decorative graphics.
- **Shape:** cards sit on 1 px lines, with no shadow. Only floating things (sheets, menus, toasts) cast `shadow-float`. Radius follows hierarchy: pills for tags and chips, `rounded-control` for inputs and buttons, `rounded-card` for panels, `rounded-sheet` for sheets.
- **Motion:** only in answer to an action (a sheet opening, a step completing, a toast arriving). Use `duration-(--motion-fast|base|slow)` and `ease-out-soft`. Reduced motion zeroes them. No entrance animation on page load.

## Tokens (Tailwind utilities)

Tailwind's default palette is switched off: only these colours exist, so `bg-gray-100` silently renders nothing.

| Role | Utilities |
|---|---|
| Page, surfaces | `bg-canvas`, `bg-surface`, `bg-sunk` |
| Lines | `border-line`, `border-line-strong` (controls; 3:1) |
| Text | `text-ink`, `text-ink-muted`, `text-ink-faint` (hints) |
| Primary (spruce) | `bg-primary text-primary-ink`, `bg-primary-soft text-primary-soft-ink`, `text-primary` |
| Now / saved (sun) | `bg-sun text-sun-ink`, `bg-sun-soft text-sun-soft-ink`, `.hatch-saved` |
| Danger | `bg-danger text-danger-ink`, `bg-danger-soft text-danger-soft-ink` |
| Over budget | `bg-warn-soft text-warn-soft-ink` |
| Coach / LLM | `bg-ai-soft text-ai-soft-ink` |

Every text/background pair above passes WCAG AA in both themes. Dark mode comes from `[data-theme=dark]` (the theme toggle): never hard-code a dark colour, and use the tokens; the variables switch for you.

Type scale (Bringhurst): `text-xs` 12, `sm` 14, `base` 16, `lg` 18, `xl` 21, `2xl` 24, `3xl` 36, `4xl` 48, `5xl` 60.

## Components

From `core_components.ex`: `flash`, `button` (`variant` primary | secondary | ghost | danger, `size` sm | md | lg, appends `class`), `input` (all types, plus `hint`), `error`, `header` (title, `subtitle`, `actions`), `table`, `list`, `icon`.

From `uform_components.ex`:

| Component | Use it for |
|---|---|
| `panel` | A block of content. `tone="today"` marks the one thing to do now; `tone="sunk"` for secondary content. |
| `tag` | Small status labels: `neutral`, `primary`, `sun`, `warn`, `danger`, `ai`. |
| `stat` | A figure and its label (remaining hours, finish date). |
| `field` | A fieldset around a custom control (level picker, day picker). |
| `level_picker`, `level_bars`, `level_change` | Skill levels 0–4 (none, aware, working, proficient, expert). |
| `skill_chip`, `origin_tag`, `remove_button` | Skills as pills: `known`, `gap`, `excluded`; origin `:added` shows "added" (to the kit graph). |
| `estimate_bar` | Any explained duration (see Direction). |
| `step_card` | A path step: `:current`, `:pending`, `:done`, `:skipped`, with an `actions` slot. |
| `progress_bar`, `budget_meter` | Steps done; finish date against the deadline (fits / over by N days). |
| `segmented` | The pace switcher (Sprint / Steady / Gentle with finish dates). |
| `timeline` | Versions or steps in order. |
| `diff_list` | A replan diff (stored path `diff` map). |
| `ai_badge` | Where coach text came from: `:ai`, `:cached`, `:fallback` (with reason), `:loading` (M4). |
| `sheet`, `show_sheet/2`, `hide_sheet/2` | Modal dialogs: a bottom sheet on phones. Render with `:if` plus `show`, and close with `on_cancel`. |
| `toast` | An in-page confirmation (flash uses the same look). |
| `skeleton`, `empty_state` | Async loading; nothing yet (with the one action that fixes it). |

`UformWeb.Format` formats durations (`7.5 h`, `45 min`), signed deltas, dates (`Tue 8 Dec`, with the year only when it differs), level names and paces. It's aliased as `Format` in every template.

## Page rules

- Start every LiveView with `<Layouts.app flash={@flash} current_scope={@current_scope} active={:today}>`. `active` highlights the tab; `width` is `narrow` for forms, `default` for most pages and `wide` for the path.
- One `<.header>` per page, in sentence case. No eyebrow labels, no all-caps, no `→` appended to buttons, and no `A · B · C` meta strings.
- Copy says what happens: buttons are verbs ("Mark done", "Add to goal"), and the toast repeats the verb ("Marked done"). Errors say what to fix, and an empty state names the one action.
- Every interactive element is a real `<button>`, `<a>` or `<input>`, gets an `id` for tests, and shows the global focus ring. Check every page at 375 px; the tab bar sits at the bottom there.
- Anything that loads asynchronously shows a `skeleton` until it arrives.
- Collections (steps, gaps, versions) are plain assigns, not streams: they are small, derived from the plan and reloaded whole.
