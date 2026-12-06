defmodule UformWeb.Dev.StyleguideLive do
  @moduledoc """
  The living style guide (dev only, `/dev/styleguide`): every token and
  component in every state it can show at rest, with sample data from
  persona Alex. Hover, focus and press show under the pointer and the Tab
  key. Used to iterate on the design and for ui-reviewer screenshots.
  """
  use UformWeb, :live_view

  alias Uform.Coach.{Result, TopicCards, TransferNotes}
  alias UformWeb.GraphLayout

  # {role, [{token, class}]}, in the order docs/design.md lists them.
  @tokens [
    {"Surfaces", [{"canvas", "bg-canvas"}, {"surface", "bg-surface"}, {"sunk", "bg-sunk"}]},
    {"Lines", [{"line", "bg-line"}, {"line-strong", "bg-line-strong"}]},
    {"Ink", [{"ink", "bg-ink"}, {"ink-muted", "bg-ink-muted"}, {"ink-faint", "bg-ink-faint"}]},
    {"Primary, the person",
     [
       {"primary", "bg-primary"},
       {"primary-hover", "bg-primary-hover"},
       {"primary-soft", "bg-primary-soft"}
     ]},
    {"Now", [{"sun", "bg-sun"}, {"sun-soft", "bg-sun-soft"}]},
    {"Cool, the instrument", [{"cool", "bg-cool"}, {"cool-soft", "bg-cool-soft"}]},
    {"Status",
     [
       {"ok", "bg-ok"},
       {"ok-soft", "bg-ok-soft"},
       {"danger", "bg-danger"},
       {"danger-soft", "bg-danger-soft"},
       {"warn-soft", "bg-warn-soft"},
       {"ai-soft", "bg-ai-soft"}
     ]}
  ]

  @sample_diff %{
    "added" => [%{"key" => "graphql", "to" => 2}],
    "removed" => [
      %{"key" => "docker", "to" => 2},
      %{"key" => "linux", "to" => 2, "was" => "done"}
    ],
    "moved" => [%{"key" => "ecto", "to" => 3}],
    "delta_minutes" => -270,
    "delta_finish_days" => -9
  }

  @names %{
    "graphql" => "GraphQL",
    "docker" => "Docker",
    "linux" => "Linux",
    "ecto" => "Ecto"
  }

  @sessions [
    %{id: 1, day: "Mon 30 Nov", step: "SQL", minutes: "40 min"},
    %{id: 2, day: "Tue 1 Dec", step: "SQL", minutes: "20 min"},
    %{id: 3, day: "Thu 3 Dec", step: "Elixir", minutes: "1.0 h"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    form =
      to_form(%{"level" => "2", "study_days" => ["1", "2", "3", "4", "5"]}, as: :sample)

    {:ok,
     assign(socket,
       page_title: "Style guide",
       tokens: @tokens,
       today: Date.utc_today(),
       pace: "steady",
       view: "list",
       note_names: %{"reactjs" => "React.js"},
       form: form,
       sheet_open?: false,
       diff: @sample_diff,
       names: @names,
       sessions: @sessions,
       graph: sample_graph(),
       map_graph: sample_map_graph(),
       card_samples: card_samples(),
       card_picks: %{}
     )}
  end

  @impl true
  def handle_event("pace", %{"option" => pace}, socket),
    do: {:noreply, assign(socket, pace: pace)}

  def handle_event("view", %{"option" => view}, socket),
    do: {:noreply, assign(socket, view: view)}

  def handle_event("change", %{"sample" => params}, socket),
    do: {:noreply, assign(socket, form: to_form(params, as: :sample))}

  def handle_event("open_sheet", _params, socket),
    do: {:noreply, assign(socket, sheet_open?: true)}

  def handle_event("close_sheet", _params, socket),
    do: {:noreply, assign(socket, sheet_open?: false)}

  # A fresh sample card answers when picked, as on Today; Reset clears it.
  def handle_event("pick_choice", %{"step" => id, "index" => index}, socket) do
    case Integer.parse(index) do
      {n, ""} ->
        {:noreply,
         socket
         |> update(:card_picks, &Map.put_new(&1, id, n))
         |> push_event("focus", %{to: "##{id}-result"})}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("reset_cards", _params, socket),
    do: {:noreply, assign(socket, card_picks: %{})}

  # The samples' Ask again and Log buttons do nothing here.
  def handle_event(event, _params, socket)
      when event in ~w(refresh_notes retry_readiness refresh_explanation log),
      do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="full">
      <.header>
        Style guide
        <:subtitle>
          Every token and component in the states it can show at rest. Hover, press and Tab
          through to see the rest. The app is light only.
        </:subtitle>
      </.header>

      <div class="space-y-16">
        <.guide_section id="sg-colour" title="Colour">
          <div class="grid gap-x-8 gap-y-6 sm:grid-cols-2 lg:grid-cols-3">
            <div :for={{role, swatches} <- @tokens}>
              <h3 class="mb-2 text-sm font-medium text-ink">{role}</h3>
              <ul class="space-y-1.5">
                <li :for={{name, class} <- swatches} class="flex items-center gap-3 text-sm">
                  <span class={["size-8 shrink-0 rounded-control border border-line", class]} />
                  <span class="text-ink-muted">{name}</span>
                </li>
              </ul>
            </div>
          </div>
        </.guide_section>

        <.guide_section id="sg-type" title="Type">
          <div class="space-y-3">
            <p class="font-display text-3xl tracking-display text-ink">
              Learn your next stack without starting over
            </p>
            <p class="font-display text-2xl tracking-display text-ink">Your path to Elixir</p>
            <p class="font-display text-xl tracking-display text-ink">Today's session</p>
            <p class="font-display text-lg tracking-display text-ink">Phoenix LiveView</p>
            <p class="max-w-prose text-base text-ink">
              Running text in Host Grotesk at 400. uform skips what carries over from the skills
              you have and plans the rest into short sessions.
            </p>
            <p class="max-w-prose text-sm text-ink-muted">
              Secondary text, for reasons and details.
            </p>
            <p class="text-xs text-ink-faint">Hints and captions.</p>
            <p class="flex flex-wrap items-baseline gap-x-3 text-sm text-ink-muted">
              <span>What the planner measured is a reading:</span>
              <.reading minutes={384} class="text-ink" />
              <.reading text="−35%" class="text-cool" />
              <.reading text="Thu 20 May 2027" class="text-ink" />
              <span>version <.reading text="3" class="text-ink" /></span>
              <.reading minutes={1722} class="text-3xl tracking-display text-ink" />
              <.struck minutes={1980} />
              <span>code is in the mono: <code class="font-mono text-xs">mix precommit</code></span>
            </p>
            <p class="max-w-prose text-base text-ink">
              A link reads like <.link href="#sg-colour" id="sg-link" class="link">this one</.link>:
              amber, underlined in line-strong.
            </p>
          </div>
        </.guide_section>

        <.guide_section id="sg-buttons" title="Buttons">
          <.guide_row title="Variants">
            <.button id="sg-btn-primary" variant="primary">Mark done</.button>
            <.button id="sg-btn-secondary">Log 20 min</.button>
            <.button id="sg-btn-ghost" variant="ghost">Skip, I know it</.button>
            <.button id="sg-btn-danger" variant="danger">Remove skill</.button>
          </.guide_row>
          <.guide_row title="Disabled">
            <.button variant="primary" disabled>Mark done</.button>
            <.button disabled>Log 20 min</.button>
            <.button variant="ghost" disabled>Skip, I know it</.button>
            <.button variant="danger" disabled>Remove skill</.button>
          </.guide_row>
          <.guide_row title="Loading, while LiveView waits">
            <.button variant="primary" class="phx-click-loading">Mark done</.button>
            <.button class="phx-click-loading">Log 20 min</.button>
          </.guide_row>
          <.guide_row title="Sizes: sm 32, md 40, lg 48 (44 on phones)">
            <.button variant="primary" size="sm">Add</.button>
            <.button variant="primary">Save your week</.button>
            <.button variant="primary" size="lg">Try the demo</.button>
            <.button size="sm" href="#sg-buttons">A link as a button</.button>
          </.guide_row>
          <.guide_row title="Try the demo: a form that posts to /demo">
            <.demo_form id="sg-demo-form" button_id="sg-try-demo" />
          </.guide_row>
        </.guide_section>

        <.guide_section id="sg-forms" title="Form controls">
          <.form
            for={@form}
            id="sample-form"
            phx-change="change"
            class="grid gap-x-10 md:grid-cols-2"
          >
            <div>
              <.input field={@form[:name]} label="Display name" placeholder="Alex" />
              <.input
                field={@form[:weekly]}
                type="number"
                label="Minutes per week"
                hint="Across all your study days"
                placeholder="300"
              />
              <.input
                id="sg-err"
                name="err"
                value="0"
                label="With an error"
                errors={["must be greater than 0"]}
              />
              <.input id="sg-off" name="off" value="alex@example.com" label="Disabled" disabled />
              <.input
                id="sg-ro"
                name="ro"
                value="Elixir backend developer"
                label="Read only"
                readonly
              />
            </div>
            <div>
              <.input
                field={@form[:pace]}
                type="select"
                label="Pace"
                options={[Sprint: "sprint", Steady: "steady", Gentle: "gentle"]}
              />
              <.input
                id="sg-pace-off"
                name="pace_off"
                type="select"
                value="steady"
                label="Disabled select"
                options={[Sprint: "sprint", Steady: "steady", Gentle: "gentle"]}
                disabled
              />
              <.input
                field={@form[:note]}
                type="textarea"
                label="A note for the coach"
                placeholder="I learn best from small projects."
              />
              <.input field={@form[:remember]} type="checkbox" label="Remind me before standup" />
              <.input id="sg-never" name="never" type="checkbox" label="A disabled choice" disabled />
              <div class="mt-2 flex items-center gap-2">
                <.button id="sg-submit" variant="primary">Save</.button>
                <span class="text-sm text-ink-muted">Inputs and buttons share 40 px.</span>
              </div>
            </div>
            <div class="md:col-span-2">
              <.field label="Level" hint="How well you know it today">
                <.level_picker id="sample-level" field={@form[:level]} label="Level" />
              </.field>
              <div class="grid gap-x-10 md:grid-cols-2">
                <.field label="Target level, small">
                  <.level_picker id="sample-target" name="target" value={3} min={1} size="sm" />
                </.field>
                <.field label="Disabled">
                  <.level_picker id="sample-off" name="off-level" value={1} min={1} disabled />
                </.field>
                <.field label="Compact, inline in a dense row">
                  <.level_picker id="sample-compact" name="compact-level" value={3} size="compact" />
                </.field>
                <.field label="With an error">
                  <.level_picker
                    id="sample-invalid"
                    name="invalid-level"
                    value={nil}
                    min={1}
                    size="sm"
                    errors={["Pick a target level."]}
                  />
                </.field>
              </div>
              <.field label="Study days">
                <.day_picker id="sample-days" field={@form[:study_days]} />
              </.field>
              <.field label="Pace">
                <.segmented id="sg-pace" label="Pace" event="pace" selected={@pace} class="max-w-md">
                  <:option value="sprint" detail="28 Apr">Sprint</:option>
                  <:option value="steady" detail="8 Jul">Steady</:option>
                  <:option value="gentle" detail="30 Nov">Gentle</:option>
                </.segmented>
              </.field>
              <.field label="Compact switch (Gaps' view)" class="mb-0">
                <.segmented
                  id="sg-view"
                  label="Show your skills as"
                  event="view"
                  selected={@view}
                  size={:sm}
                >
                  <:option value="list">List</:option>
                  <:option value="graph">Graph</:option>
                </.segmented>
              </.field>
            </div>
          </.form>
        </.guide_section>

        <.guide_section id="sg-tags" title="Tags and badges">
          <.guide_row title="Tag tones">
            <.tag>neutral</.tag>
            <.tag tone="primary">yours</.tag>
            <.tag tone="sun" icon="hero-sun-mini">today</.tag>
            <.tag tone="cool">estimate</.tag>
            <.tag tone="ok" icon="hero-check-mini">fits, 63 days to spare</.tag>
            <.tag tone="warn" icon="hero-exclamation-triangle-mini">over by 8 days</.tag>
            <.tag tone="danger">removed</.tag>
            <.tag tone="ai">coach</.tag>
          </.guide_row>
          <.guide_row title="Where coach text came from">
            <.ai_badge status={:ai} />
            <.ai_badge status={:cached} />
            <.ai_badge status={:cached} reason="AI took too long" />
            <.ai_badge status={:cached} reason="AI is overloaded" />
            <.ai_badge status={:fallback} reason="timed out" />
            <.ai_badge status={:fallback} label="Matched by keywords" reason="AI took too long" />
            <.ai_badge status={:fallback} label="No match" reason="AI is unavailable" />
            <.ai_badge status={:loading} label="Reading your goal" />
            <.ai_badge status={:loading} />
          </.guide_row>
          <.guide_row title="Skill chips">
            <.skill_chip name="React.js" level={4} tone="known" />
            <.skill_chip name="TypeScript" level={4} tone="known">
              <:action><.remove_button label="Remove TypeScript" /></:action>
            </.skill_chip>
            <.skill_chip name="Elixir" tone="gap" origin={:added} />
            <.skill_chip name="Ecto" tone="gap" origin={:added} level={0} />
            <.skill_chip name="Docker" tone="excluded" />
            <.skill_chip name="Ash Framework" origin={:user} />
            <.skill_chip name="Nx" origin={:ai} />
          </.guide_row>
        </.guide_section>

        <.guide_section id="sg-reading" title="The transfer reading">
          <div class="grid max-w-3xl gap-x-10 gap-y-8 md:grid-cols-2">
            <.estimate_bar minutes={384} base_minutes={656} discount={0.35} transfer_from="React.js" />
            <.estimate_bar
              minutes={1254}
              base_minutes={1786}
              discount={0.22}
              transfer_from="Next.js"
              progress={600}
            />
            <.estimate_bar minutes={1782} base_minutes={1980} experience_factor={0.9} />
            <.estimate_bar minutes={720} base_minutes={600} experience_factor={1.2} />
          </div>
          <div class="mt-8 max-w-3xl space-y-2 text-sm">
            <p class="flex flex-wrap items-baseline gap-x-2">
              <.struck minutes={840} />
              <.reading minutes={660} class="text-base text-ink" />
              <.transfer_phrase discount={0.13} from="Docker" />
            </p>
            <p class="text-ink-muted">
              <.why_skipped reason={{:transfer, 0.5, "React.js", " leaves under 30 min."}} />
            </p>
          </div>
          <p class="mt-4 max-w-prose text-sm text-ink-muted">
            Cool is what the planner measured, hatched where a known skill saves time; amber is
            yours: the time you've studied and the skill the saving came from.
          </p>
        </.guide_section>

        <.guide_section id="sg-steps" title="Path steps">
          <div class="space-y-3">
            <.step_card
              id="sg-step-current"
              position={3}
              name="Elixir"
              from={0}
              to={3}
              minutes={1782}
              base_minutes={1980}
              progress={60}
              experience_factor={0.9}
              origin={:added}
              reasons={["Goal requires it", "Needed for Phoenix, Ecto and OTP"]}
              state={:current}
              lead
            >
              <:actions>
                <.button variant="primary">Mark done</.button>
                <.button>Log 20 min</.button>
                <.button variant="ghost">Skip, I know it</.button>
              </:actions>
            </.step_card>
            <.step_card
              id="sg-step-pending"
              position={8}
              name="Phoenix LiveView"
              from={0}
              to={2}
              minutes={384}
              base_minutes={656}
              discount={0.35}
              transfer_from="React.js"
              transfer_note="Assigns and events map onto state and props; the server owns the state."
              importance={:recommended}
              origin={:added}
              reasons={["Goal requires it"]}
            />
          </div>
          <h3 class="mt-8 mb-3 text-sm font-medium text-ink">
            As rows in one surface (<code class="font-mono text-xs">frame=false</code>)
          </h3>
          <.panel class="divide-y divide-line overflow-hidden [&>article]:px-4 sm:[&>article]:px-5">
            <.step_card
              id="sg-step-done"
              position={1}
              name="SQL"
              from={1}
              to={2}
              minutes={432}
              base_minutes={480}
              state={:done}
              frame={false}
              class="py-4"
            />
            <.step_card
              id="sg-step-skipped"
              name="Functional programming"
              from={0}
              to={1}
              minutes={24}
              base_minutes={120}
              discount={0.8}
              transfer_from="TypeScript"
              state={:skipped}
              skip_reason={{:transfer, 0.8, "TypeScript", " leaves under 30 min."}}
              frame={false}
              class="py-4"
            />
            <.step_card
              id="sg-row-user-skipped"
              position={5}
              name="Git"
              from={1}
              to={2}
              minutes={120}
              base_minutes={120}
              state={:skipped}
              skip_reason="You skipped it."
              frame={false}
              class="py-4"
            />
            <.step_card
              id="sg-row-current"
              position={3}
              name="Elixir"
              from={0}
              to={3}
              minutes={1782}
              base_minutes={1980}
              progress={60}
              experience_factor={0.9}
              state={:current}
              frame={false}
              class="bg-sun-soft py-4"
            />
            <.step_card
              id="sg-row-pending"
              position={4}
              name="ExUnit"
              from={0}
              to={2}
              minutes={250}
              base_minutes={360}
              discount={0.3}
              transfer_from="Jest"
              transfer_note="Describe blocks, assertions and mocks carry over."
              reasons={["Goal requires it"]}
              fold
              frame={false}
              class="py-4"
            />
          </.panel>
        </.guide_section>

        <.guide_section id="sg-coach-notes" title="Coach notes">
          <p class="mb-4 max-w-prose text-sm text-ink-muted">
            The compact form: the suggestion, the practice task and the first carry-over, the rest
            behind "More from the coach". On Today the zone sits under the step's actions; on Path
            it bleeds under the row. The loading skeleton is drawn at the answer's size (longer on
            phones), and Ask again keeps the notes at full strength while it runs, with its spinner
            and aria-busy carrying the state. Backtick spans are set in code.
          </p>
          <div class="grid max-w-5xl gap-6 md:grid-cols-2">
            <.coach_notes
              :for={
                {id, result} <- [
                  {"sg-notes-loading", :loading},
                  {"sg-notes-ai", sample_notes(:ai, nil)},
                  {"sg-notes-asking", {:loading, sample_notes(:ai, nil)}},
                  {"sg-notes-cached", sample_notes(:cached, :timeout)},
                  {"sg-notes-fallback", sample_notes(:fallback, :overloaded)}
                ]
              }
              id={id}
              result={result}
              step_id={id}
              step_name="LiveView"
              minutes={684}
              names={@note_names}
              class="rounded-card p-4"
            />
          </div>
          <p class="mt-8 mb-4 max-w-prose text-sm text-ink-muted">
            As reference beside Today's session card (<code>reference</code>): the badge, the
            Reference toggle and Ask for new notes share one row, the suggestion stays in view, and
            everything else waits behind Reference (drawn open here with <code>open</code>). Notes
            that add nothing beside the card render nothing at all, not a chip and a button.
          </p>
          <div class="grid max-w-5xl gap-6 md:grid-cols-2">
            <.coach_notes
              id="sg-notes-reference"
              result={sample_notes(:ai, nil)}
              step_id="sg-notes-reference"
              step_name="LiveView"
              minutes={684}
              names={@note_names}
              reference
              open
              class="rounded-card p-4"
            />
            <figure
              id="sg-notes-reference-empty"
              class="rounded-card border border-dashed border-line-strong p-4"
            >
              <.coach_notes
                id="sg-notes-reference-none"
                result={sample_plain_notes()}
                step_id="sg-notes-reference-none"
                step_name="LiveView"
                minutes={684}
                names={@note_names}
                reference
              />
              <figcaption class="text-sm text-ink-muted">
                Nothing renders here: these notes keep the estimate and offer only a micro-task, which
                the card's own task replaces.
              </figcaption>
            </figure>
          </div>
          <p class="mt-8 mb-4 max-w-prose text-sm text-ink-muted">
            On Today, under the card: a hairline in the tint's own ink at 20% marks where the card
            ends and the notes begin. The panel shows one AI-off chip: when the card's badge says the
            AI is off, the notes leave theirs out (<code>ai_off_shown</code>).
          </p>
          <.panel id="sg-notes-under-card" class="max-w-3xl overflow-hidden">
            <.session_card
              id="sg-notes-card"
              step_id="sg-notes-card"
              class="px-4 py-4 sm:px-6"
              {standard_session(@card_samples)}
            />
            <.coach_notes
              id="sg-notes-under"
              result={sample_notes(:fallback, :overloaded)}
              step_id="sg-notes-under"
              step_name="Elixir"
              minutes={684}
              names={@note_names}
              reference
              ai_off_shown
              class="border-t border-ai-soft-ink/20 px-4 py-4 sm:px-6"
            />
          </.panel>
          <p class="mt-8 mb-4 max-w-prose text-sm text-ink-muted">
            Every coach answer has the same Ask again (<code>ask_again/1</code>). It keeps the
            coach's tint on the plain sheet too, as at the head of the readiness self-check; only a
            standard summary, which the coach didn't write, takes the quiet tone.
          </p>
          <div class="grid max-w-5xl gap-6 md:grid-cols-2">
            <div
              id="sg-ask-again-readiness"
              class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1 rounded-card border border-line bg-surface p-4 max-sm:min-h-11 max-sm:gap-x-7"
            >
              <.ai_badge status={:fallback} label="Self-check" reason="AI answer failed checks" />
              <.ask_again id="sg-ask-again-ai" event="retry_readiness" class="max-sm:-ml-4" />
            </div>
            <div
              id="sg-ask-again-standard"
              class="flex min-h-8 flex-wrap items-center gap-x-3 gap-y-1 rounded-card border border-line bg-surface p-4 max-sm:min-h-11"
            >
              <.ai_badge status={:fallback} label="Standard summary" reason="AI took too long" />
              <.ask_again
                id="sg-ask-again-plain"
                event="refresh_explanation"
                tone={:plain}
                class="ml-auto"
              />
            </div>
          </div>
        </.guide_section>

        <.guide_section id="sg-session-card" title="Session card">
          <p class="mb-4 max-w-prose text-sm text-ink-muted">
            One card per session on Today, under the step's actions, on the coach's tint: the
            topic's title with its badge at the row's end, one sentence that places the session,
            the idea as the lede, then the only two labelled blocks, Your task and a quick check
            that answers at once (the topic's tally joins the result line after a pick). Today's
            Log closes the card, so its notice follows it. Every state it can show; the fresh card
            comes first at Today's width, so pick a choice on it to see it answer.
          </p>
          <%!-- always there, so a pick never moves the cards under the pointer --%>
          <.button
            id="sg-card-reset"
            size="sm"
            phx-click="reset_cards"
            disabled={@card_picks == %{}}
            class="mb-6"
          >
            Reset the fresh card
          </.button>
          <%!-- Today's column is max-w-3xl --%>
          <.card_sample sample={hd(@card_samples)} picks={@card_picks} class="max-w-3xl" />
          <div class="mt-8 grid gap-x-6 gap-y-8 lg:grid-cols-2">
            <.card_sample :for={sample <- tl(@card_samples)} sample={sample} picks={@card_picks} />
          </div>
        </.guide_section>

        <.guide_section id="sg-budget" title="Budget, progress and figures">
          <div class="grid max-w-4xl gap-x-12 gap-y-8 md:grid-cols-2">
            <.budget_meter
              id="sg-budget-over"
              today={@today}
              finish_on={Date.add(@today, 215)}
              deadline={Date.add(@today, 207)}
              remaining_minutes={9222}
            />
            <.budget_meter
              id="sg-budget-fits"
              today={@today}
              finish_on={Date.add(@today, 144)}
              deadline={Date.add(@today, 207)}
              remaining_minutes={7542}
            />
            <.budget_meter
              id="sg-budget-none"
              today={@today}
              finish_on={Date.add(@today, 144)}
              remaining_minutes={7542}
            />
            <div>
              <p class="mb-2 text-sm text-ink-muted">
                <.reading text="2 of 11" class="text-ink" /> steps done
              </p>
              <.progress_bar id="sg-progress" value={2} max={11} label="Steps done" />
            </div>
          </div>
          <dl class="mt-8 grid max-w-xl grid-cols-3 gap-6">
            <.stat label="Steps done">
              <.reading text="2 of 11" />
              <:extra><.progress_bar value={2} max={11} label="Steps done" /></:extra>
            </.stat>
            <.stat label="To go"><.reading minutes={9060} /></.stat>
            <.stat label="Finish" detail="Steady pace"><.reading text="Thu 8 Jul" /></.stat>
          </dl>
        </.guide_section>

        <.guide_section id="sg-history" title="Timeline and replan diff">
          <div class="grid max-w-4xl gap-x-12 gap-y-8 md:grid-cols-2">
            <.timeline id="sg-timeline">
              <:item id="t1" state={:done}>
                <p class="font-medium text-ink">SQL</p>
                <p class="text-sm text-ink-muted">Done on Wed 2 Dec</p>
              </:item>
              <:item id="t2" state={:current}>
                <p class="font-medium text-ink">Elixir</p>
                <p class="text-sm text-ink-muted">Today, 20 min</p>
              </:item>
              <:item id="t3" state={:pending}>
                <p class="font-medium text-ink">ExUnit</p>
                <p class="text-sm text-ink-muted">From Mon 4 Jan</p>
              </:item>
              <:item id="t4" state={:skipped}>
                <p class="font-medium text-ink-muted">Functional programming</p>
                <p class="text-sm text-ink-muted">Under 30 min, so uform skips it</p>
              </:item>
            </.timeline>
            <.diff_list diff={@diff} names={@names} previous_version={2} />
            <.timeline id="sg-versions">
              <:item id="v3" state={:active}>
                <p class="text-ink">
                  Version <span class="font-medium tabular-nums">3</span>
                  <.tag tone="cool" class="ml-1">active</.tag>
                </p>
                <p class="text-sm text-ink-muted">The version in force: a solid cool point</p>
              </:item>
              <:item id="v2" state={:superseded}>
                <p class="text-ink">Version <span class="font-medium tabular-nums">2</span></p>
                <p class="text-sm text-ink-muted">
                  An earlier version: a small solid point (past, never hollow)
                </p>
              </:item>
              <:item id="v1" state={:superseded}>
                <p class="text-ink">Version <span class="font-medium tabular-nums">1</span></p>
                <p class="text-sm text-ink-muted">First plan</p>
              </:item>
            </.timeline>
          </div>
        </.guide_section>

        <.guide_section id="sg-graph" title="Skill graph">
          <p class="mb-3 max-w-prose text-sm text-ink-muted">
            Gaps' graph view: every tone, a removed prerequisite and a name too long for its box
            (the full name is in its title). On a phone it scrolls sideways in its panel.
          </p>
          <.panel class="max-w-4xl">
            <.skill_graph
              id="sg-skill-graph"
              layout={@graph}
              label="A sample goal's skills"
              class="rounded-card p-4 sm:p-5"
            />
          </.panel>
          <p class="mt-8 mb-3 max-w-prose text-sm text-ink-muted">
            A skill map's preview as a <code>graph_figure</code>: names on two lines
            (<code>label_lines: 2</code>) in taller boxes, each with the plan's estimate. Where it
            can't fit, it scrolls sideways and the caption says so.
          </p>
          <div class="max-w-3xl">
            <.graph_figure
              id="sg-map-graph"
              hint_id="sg-map-graph-hint"
              layout={@map_graph}
              label="A sample skill map"
            />
          </div>
        </.guide_section>

        <.guide_section id="sg-surfaces" title="Panels">
          <div class="grid gap-4 md:grid-cols-3">
            <.panel class="p-5">
              <h3 class="font-display text-lg text-ink">Plain</h3>
              <p class="mt-1 text-sm text-ink-muted">A block of content on the surface.</p>
            </.panel>
            <.panel tone="today" class="p-5">
              <h3 class="font-display text-lg text-ink">Today</h3>
              <p class="mt-1 text-sm text-ink-muted">The one thing to do now: the amber edge.</p>
            </.panel>
            <.panel tone="sunk" class="p-5">
              <h3 class="font-display text-lg text-ink">Sunk</h3>
              <p class="mt-1 text-sm text-ink-muted">Secondary content, in the well.</p>
            </.panel>
          </div>
        </.guide_section>

        <.guide_section id="sg-chaos" title="Chaos chip">
          <p class="mb-3 text-sm text-ink-muted">
            In the top bar when UFORM_CHAOS=1; the options open in a dropdown.
          </p>
          <div class="flex min-h-96 justify-end">
            <.chaos_panel chaos={%{fault: :overloaded}} />
          </div>
        </.guide_section>

        <.guide_section id="sg-feedback" title="Toasts, flash, empty and loading">
          <div class="grid gap-4 md:grid-cols-2">
            <.toast kind={:success} title="Marked SQL done">Next up: Elixir, 20 minutes.</.toast>
            <.toast kind={:warn} title="Over budget">
              Steady pace finishes 8 days after the deadline.
            </.toast>
            <.toast kind={:info}>Path updated to version 3.</.toast>
            <.toast kind={:error} title="Couldn't save">Pick at least one study day.</.toast>
            <.flash id="sg-flash-info" kind={:info} title="Saved">Your week is up to date.</.flash>
            <.flash id="sg-flash-error" kind={:error} title="Couldn't plan">
              Some skills build on each other in a loop.
            </.flash>
            <.empty_state id="sg-empty" title="No path yet" icon="hero-map">
              Pick a goal and uform plans the steps.
              <:actions><.button variant="primary">Pick a goal</.button></:actions>
            </.empty_state>
            <.panel class="p-5"><.skeleton lines={4} label="Loading the path" /></.panel>
          </div>
        </.guide_section>

        <.guide_section id="sg-data" title="Table and data list">
          <div class="grid max-w-4xl gap-x-12 gap-y-8 md:grid-cols-2">
            <.table id="sg-table" rows={@sessions}>
              <:col :let={s} label="Day"><span class="font-medium tabular-nums">{s.day}</span></:col>
              <:col :let={s} label="Step">{s.step}</:col>
              <:col :let={s} label="Studied">
                <span class="font-medium tabular-nums">{s.minutes}</span>
              </:col>
            </.table>
            <.list>
              <:item title="Goal">Elixir backend developer</:item>
              <:item title="Week"><span class="font-medium tabular-nums">5 h</span> on 5 days</:item>
              <:item title="Deadline">
                <span class="font-medium tabular-nums">Wed 30 Jun 2027</span>
              </:item>
            </.list>
          </div>
        </.guide_section>

        <.guide_section id="sg-sheet-section" title="Sheet">
          <.button phx-click="open_sheet" id="open-sheet">Open the sheet</.button>
          <.sheet
            :if={@sheet_open?}
            id="sg-sheet"
            show
            on_cancel={JS.push("close_sheet")}
          >
            <:title>Add a skill</:title>
            <.input name="q" value="" label="Search the catalog" placeholder="GraphQL, Rust, Kafka" />
            <:actions>
              <.button phx-click={JS.exec("data-cancel", to: "#sg-sheet")}>Cancel</.button>
              <.button variant="primary">Add to goal</.button>
            </:actions>
          </.sheet>
        </.guide_section>
      </div>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp guide_section(assigns) do
    ~H"""
    <section id={@id} aria-labelledby={"#{@id}-title"}>
      <h2
        id={"#{@id}-title"}
        class="mb-6 border-b border-line pb-2 font-display text-xl tracking-display text-ink"
      >
        {@title}
      </h2>
      {render_slot(@inner_block)}
    </section>
    """
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp guide_row(assigns) do
    ~H"""
    <div class="mt-6 first:mt-0">
      <h3 class="mb-3 text-sm font-medium text-ink">{@title}</h3>
      <div class="flex flex-wrap items-center gap-3">{render_slot(@inner_block)}</div>
    </div>
    """
  end

  # Six skills in three columns, every tone: the goal's own (amber edge),
  # one to learn first, one known, one covered (the planner skipped it) and
  # one removed, which still sits left of what needs it.
  defp sample_graph do
    nodes = [
      %{key: "elixir", label: "Elixir", detail: "known", tone: :known},
      %{key: "html", label: "HTML", detail: "covered", tone: :known},
      %{key: "sql", label: "SQL", detail: "removed", tone: :excluded},
      %{key: "phoenix", label: "Phoenix", detail: Format.duration(720), tone: :gap},
      %{key: "ecto", label: "Ecto", detail: Format.duration(384), tone: :goal},
      %{
        key: "liveview",
        label: "Phoenix LiveView with function components",
        detail: Format.duration(570),
        tone: :goal
      }
    ]

    edges = [
      {"elixir", "phoenix"},
      {"html", "phoenix"},
      {"elixir", "ecto"},
      {"sql", "ecto"},
      {"phoenix", "liveview"}
    ]

    GraphLayout.layout(nodes, edges)
  end

  # One state of the card, captioned, as a zone in a plain panel (on Today it
  # is a zone of the session panel). A sample's own pick wins until a click
  # on its fresh card records one. A sample with `log` shows Today's Log at
  # its foot.
  attr :sample, :map, required: true
  attr :picks, :map, required: true
  attr :class, :any, default: "min-w-0"

  defp card_sample(assigns) do
    assigns = assign(assigns, :id, "sg-card-#{assigns.sample.key}")

    ~H"""
    <figure class={@class}>
      <figcaption class="mb-2 text-sm text-ink-muted">{@sample.label}</figcaption>
      <.panel class="overflow-hidden">
        <.session_card
          id={@id}
          step_id={@id}
          picked={Map.get(@picks, @id, @sample.picked)}
          class="px-4 py-4 sm:px-6"
          {@sample.attrs}
        >
          <:actions :if={@sample[:log]}>
            <.button id={"#{@id}-log"} phx-click="log" class="max-sm:w-full">Log 20 min</.button>
          </:actions>
        </.session_card>
      </.panel>
    </figure>
    """
  end

  # Every state a session card can show, as Today would pass it: a fresh
  # card, the same card answered right and wrong, the standard session (a
  # failed call), and loading with and without the topic list.
  defp card_samples do
    topic = %{topic_title: "Pattern matching", topic_count: 12}

    slot = %{
      topic: 2,
      card: 1,
      batch: 0,
      in_batch: 1,
      kind: :practise,
      topic_sessions: 7,
      total: 84
    }

    answered = fn result, tally ->
      Map.merge(topic, %{result: result, slot: slot, card: sample_card(), tally: tally})
    end

    [
      %{
        key: "fresh",
        label: "A fresh card, with Today's Log at its foot",
        picked: nil,
        log: true,
        attrs: answered.(%Result{status: :ai}, %{right: 1, answered: 2})
      },
      %{
        key: "right",
        label: "Answered right (a stored card)",
        picked: 1,
        attrs: answered.(%Result{status: :cached}, %{right: 2, answered: 2})
      },
      %{
        key: "wrong",
        label: "Answered wrong",
        picked: 0,
        attrs: answered.(%Result{status: :ai}, %{right: 1, answered: 2})
      },
      %{
        key: "fallback",
        label: "The standard session, after a failed call",
        picked: nil,
        attrs: %{
          result: %Result{status: :fallback, reason: :overloaded},
          # the standard phases of an 84-session step are [2, 30, 30, 20, 2]
          slot: %{slot | topic: 1, card: 0, kind: :try, topic_sessions: 30},
          topic_title: "Core ideas",
          topic_count: 5,
          card: %TopicCards.Card{
            kind: :try,
            idea:
              "A few core ideas carry most of Elixir, and the rest of this step builds on them.",
            task:
              "Find the pages on core ideas in the official Elixir docs and read them with a " <>
                "terminal open. Type the first example in yourself rather than pasting it, run " <>
                "it, then change one thing and run it again.",
            doc_url: "",
            check: nil
          }
        }
      },
      %{
        key: "loading-topics",
        label: "Loading, before the topic list",
        picked: nil,
        attrs: %{state: :loading, loading_label: "Planning Elixir's topics"}
      },
      %{
        key: "loading-cards",
        label: "Loading the cards, the topic known",
        picked: nil,
        attrs: Map.merge(topic, %{state: :loading, slot: slot})
      }
    ]
  end

  defp sample_card do
    %TopicCards.Card{
      kind: :practise,
      idea:
        "A `case` tries each pattern in order and runs the first that matches. A pattern " <>
          "can pull values out of a tuple or a map as it matches.",
      task:
        "Write a function that takes `{:ok, value}` or `{:error, reason}` and returns a " <>
          "sentence for each. Call it in `iex` with both, then with `:oops`, and read the error.",
      doc_url: "https://hexdocs.pm/elixir/pattern-matching.html",
      check: %TopicCards.Card.Check{
        question: "What happens when no clause of a `case` matches?",
        choices: [
          "It returns `nil`",
          "It raises a `CaseClauseError`",
          "It runs the last clause anyway",
          "It returns the value unchanged"
        ],
        answer: 1,
        why:
          "A `case` has to match. With no matching clause it raises, so add a catch-all `_` " <>
            "clause when other values can arrive."
      }
    }
  end

  # The standard session's card, as its sample passes it.
  defp standard_session(samples),
    do: Enum.find_value(samples, &(&1.key == "fallback" && &1.attrs))

  # Notes that keep the estimate and offer only a micro-task: as reference
  # beside a session card they add nothing, so they render nothing.
  defp sample_plain_notes do
    notes =
      TransferNotes.load(%{
        "carries_over" => [],
        "differs" => [],
        "pitfalls" => [],
        "adjust" => %{"action" => "keep", "pct" => 0, "reason" => "Fine as it is."},
        "micro_task" => "build a counter LiveView",
        "doc_links" => []
      })

    %Result{status: :ai, value: notes}
  end

  # A skill map from outside the catalog, whose names run long: some wrap
  # onto a second line, and one is cut there.
  defp sample_map_graph do
    nodes = [
      %{key: "u-dive", label: "Scuba diving certification", detail: "16 h", tone: :gap},
      %{key: "u-buoyancy", label: "Buoyancy control", detail: "30 h", tone: :gap},
      %{key: "u-housing", label: "Camera housing and care", detail: "6 h", tone: :gap},
      %{
        key: "u-reef",
        label: "Marine life and reef etiquette for photographers",
        detail: "6 h",
        tone: :goal
      },
      %{key: "u-macro", label: "Macro photography", detail: "12 h", tone: :goal}
    ]

    edges = [
      {"u-dive", "u-buoyancy"},
      {"u-dive", "u-reef"},
      {"u-buoyancy", "u-macro"},
      {"u-housing", "u-macro"}
    ]

    GraphLayout.layout(nodes, edges, label_lines: 2)
  end

  # A saved answer's shape, for the coach-notes states.
  defp sample_notes(status, reason) do
    notes =
      TransferNotes.load(%{
        "carries_over" => [
          %{
            "from" => "reactjs",
            "note" => "Components, props and state map onto function components and assigns."
          },
          %{"from" => "experience", "note" => "You already think in events and async updates."}
        ],
        "differs" => ["State lives on the server, not in the browser."],
        "pitfalls" => ["Keeping UI-only state on the server when CSS would do."],
        "adjust" => %{
          "action" => "shorten",
          "pct" => 20,
          "reason" => "You can skim the first half."
        },
        "micro_task" => "build a counter LiveView with `mix phx.new` and one button",
        "doc_links" => [
          %{"title" => "LiveView docs", "url" => "https://hexdocs.pm/phoenix_live_view"}
        ]
      })

    %Result{status: status, value: notes, reason: reason}
  end
end
