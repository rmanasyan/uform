# Page width: one frame, wide screens split (design)

Approved by the user on day 3 (6 Dec) from mockups (`.hallmark/shots/width/compare.html` and `option-c.html`, gitignored).

## Why

The landing page sits on a `max-w-5xl` column and the app screens on `max-w-3xl`, so a signed-in user going from the landing page to Today sees the wordmark and the tabs jump 128 px, and the landing page reads wider than the app.

## Goal, non-goals, anti-goals

- **Goal:** no bar or page-edge jump between any two pages, signed in or out; app screens use the wide frame on purpose rather than stretching.
- **Non-goals:** no change at phone widths; no new content; the landing page, log in and sign up keep their layouts.
- **Anti-goals:** a screen that just stretches (long empty runs between a name and its hours), or a side column that hides what leads the screen.

## Approaches (the user picked C)

- **A.** One `max-w-5xl` frame; app screens hold their text to `max-w-3xl` from the left edge. Least work; leaves open canvas right of app content.
- **B.** Everything at `max-w-3xl`; the landing page stacks. Least risk to the app; the landing page loses its two-column first screen.
- **C (picked).** Everything at `max-w-5xl`; screens with a leading object split into a main column and a side column. Most work; uses the width.

## The design

- **One column.** `Layouts.app` gives the bar and `<main>` one `max-w-5xl` column on every page, signed in or out. The `width` attr keeps `"narrow"` (a form: content held to `max-w-xl` from the left edge) and `"default"`; `"wide"` goes, since every page is now that wide (`home.html.heex` and the style guide drop it).
- **The split.** A new `Layouts.split/1` (in `layouts.ex`, because `uform_components.ex` is being edited by two other sessions) takes a `main` and an `aside` slot. Below `lg` it is one column, main first, then aside (the DOM order, so focus and screen-reader order match what you see). From `lg` it is `minmax(0,1fr)` beside a `20rem` aside with a `3rem` gap, both starting at the top.
- **Per screen, from `lg`:**
  - **Today:** main is the session card (`#session`); aside is "Your path" (`#standing`, its `mt-10` only below `lg`). The readiness sheet and notices stay where they are.
  - **Path:** main is Steps then Skipped; aside is "Pace and deadline" (`#plan-fit`; the three paces stack in one column) then Export (each row's button under its text). On phones the pace block now follows the steps (the user accepted this).
  - **Gaps (list):** main is "To learn"; aside is "Left out of your path". **Gaps (graph):** the panel takes the column's full width; the centred overhang (`--graph-figure`, `lg:ml-[calc(…)]`, the 61rem clamp) goes. Past the column it scrolls inside the panel, as now.
  - **Progress:** the stats row keeps the full width; "Done so far" and "Versions" sit side by side in two equal columns.
  - **Profile, Settings, auth pages, landing:** no re-layout. Profile's table takes the full width; Settings stays narrow.
- **Loading states** draw the same split (each screen's skeleton), so nothing jumps when data arrives.
- **Docs:** `docs/design.md` Page rules and the skill graph's Size rule, the `Layouts` moduledoc, the Gaps moduledoc and comment; the decision folded into D9 (the work log is at its 200-line cap).

## Left to the builder

- The exact skeleton shapes inside each split.
- Spacing inside an aside (headings and panels keep their current components and sizes).
- Whether a setup or empty state needs a cap at the wide frame (check in review).
