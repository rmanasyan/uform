defmodule UformWeb.Dev.StyleguideLive do
  @moduledoc """
  The living style guide (dev only, `/dev/styleguide`): every token and
  component in every state, with sample data from persona Alex. Used to
  iterate on the design and for qa-verifier screenshots.
  """
  use UformWeb, :live_view

  @tokens [
    {"canvas", "bg-canvas"},
    {"surface", "bg-surface"},
    {"sunk", "bg-sunk"},
    {"line", "bg-line"},
    {"line-strong", "bg-line-strong"},
    {"ink", "bg-ink"},
    {"ink-muted", "bg-ink-muted"},
    {"primary", "bg-primary"},
    {"primary-soft", "bg-primary-soft"},
    {"sun", "bg-sun"},
    {"sun-soft", "bg-sun-soft"},
    {"danger", "bg-danger"},
    {"danger-soft", "bg-danger-soft"},
    {"warn-soft", "bg-warn-soft"},
    {"ai-soft", "bg-ai-soft"}
  ]

  @sample_diff %{
    "added" => [%{"key" => "graphql", "to" => 2}],
    "removed" => [%{"key" => "docker", "to" => 2}, %{"key" => "linux", "to" => 2}],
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

  @impl true
  def mount(_params, _session, socket) do
    form = to_form(%{"level" => "2", "study_days" => ["1", "2", "3", "4", "5"]}, as: :sample)

    {:ok,
     assign(socket,
       page_title: "Style guide",
       tokens: @tokens,
       today: Date.utc_today(),
       pace: "steady",
       form: form,
       sheet_open?: false,
       diff: @sample_diff,
       names: @names
     )}
  end

  @impl true
  def handle_event("pace", %{"option" => pace}, socket),
    do: {:noreply, assign(socket, pace: pace)}

  def handle_event("change", %{"sample" => params}, socket),
    do: {:noreply, assign(socket, form: to_form(params, as: :sample))}

  def handle_event("open_sheet", _params, socket),
    do: {:noreply, assign(socket, sheet_open?: true)}

  def handle_event("close_sheet", _params, socket),
    do: {:noreply, assign(socket, sheet_open?: false)}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="wide">
      <.header>
        Style guide
        <:subtitle>
          Tokens and components in every state. Toggle the theme in the top bar to check dark mode.
        </:subtitle>
      </.header>

      <div class="space-y-12">
        <.guide_section title="Colour tokens">
          <div class="grid grid-cols-3 gap-3 sm:grid-cols-5">
            <div :for={{name, class} <- @tokens} class="text-xs">
              <div class={["h-14 rounded-control border border-line", class]} />
              <p class="mt-1 font-medium text-ink">{name}</p>
            </div>
          </div>
        </.guide_section>

        <.guide_section title="Type">
          <div class="space-y-2">
            <p class="font-display text-5xl font-bold tracking-tight">153.7 h</p>
            <p class="font-display text-3xl font-bold tracking-tight">
              Learn the stack you're moving to
            </p>
            <p class="font-display text-xl font-semibold">Phoenix LiveView</p>
            <p class="max-w-prose text-base text-ink">
              Body text in the system sans. uform skips what carries over from the skills you have and plans the rest into short sessions.
            </p>
            <p class="text-sm text-ink-muted">Secondary text, for reasons and details.</p>
            <p class="text-xs text-ink-faint">Hints and captions.</p>
          </div>
        </.guide_section>

        <.guide_section title="Buttons">
          <div class="flex flex-wrap items-center gap-3">
            <.button variant="primary">Done</.button>
            <.button>Log 20 min</.button>
            <.button variant="ghost">Skip</.button>
            <.button variant="danger">Remove</.button>
            <.button variant="primary" size="sm">Small</.button>
            <.button variant="primary" size="lg">Try the demo</.button>
            <.button variant="primary" disabled>Disabled</.button>
          </div>
        </.guide_section>

        <.guide_section title="Tags and badges">
          <div class="flex flex-wrap gap-2">
            <.tag>neutral</.tag>
            <.tag tone="primary" icon="hero-check-mini">on track</.tag>
            <.tag tone="sun" icon="hero-bolt-mini">−35% from React.js</.tag>
            <.tag tone="warn" icon="hero-exclamation-triangle-mini">over by 8 days</.tag>
            <.tag tone="danger">removed</.tag>
            <.tag tone="ai">AI</.tag>
          </div>
          <div class="mt-4 flex flex-wrap gap-2">
            <.ai_badge status={:ai} />
            <.ai_badge status={:cached} />
            <.ai_badge status={:fallback} reason="timed out" />
            <.ai_badge status={:loading} />
          </div>
        </.guide_section>

        <.guide_section title="Form controls">
          <.form for={@form} id="sample-form" phx-change="change" class="max-w-md">
            <.input field={@form[:name]} label="Display name" placeholder="Alex" />
            <.input
              field={@form[:weekly]}
              type="number"
              label="Minutes per week"
              hint="Across all your study days"
            />
            <.input
              name="err"
              value=""
              label="With an error"
              errors={["must be greater than 0"]}
            />
            <.input
              field={@form[:pace]}
              type="select"
              label="Pace"
              options={[Sprint: "sprint", Steady: "steady", Gentle: "gentle"]}
            />
            <.field label="Level" hint="How well you know it today">
              <.level_picker id="sample-level" field={@form[:level]} label="Level" />
            </.field>
            <.field label="Target level">
              <.level_picker id="sample-target" name="target" value={3} min={1} size="sm" />
            </.field>
            <.field label="Study days">
              <.day_picker id="sample-days" field={@form[:study_days]} />
            </.field>
            <.input field={@form[:remember]} type="checkbox" label="Remind me before standup" />
          </.form>
        </.guide_section>

        <.guide_section title="Skill chips">
          <div class="flex flex-wrap gap-2">
            <.skill_chip name="React.js" level={4} tone="known" />
            <.skill_chip name="TypeScript" level={4} tone="known">
              <:action><.remove_button label="Remove TypeScript" /></:action>
            </.skill_chip>
            <.skill_chip name="Elixir" tone="gap" origin={:added} />
            <.skill_chip name="Ecto" tone="gap" origin={:added} level={0} />
            <.skill_chip name="Docker" tone="excluded" />
            <.skill_chip name="Ash Framework" origin={:user} />
            <.skill_chip name="Nx" origin={:ai} />
          </div>
        </.guide_section>

        <.guide_section title="Estimate bar">
          <div class="max-w-md space-y-6">
            <.estimate_bar minutes={384} base_minutes={656} discount={0.35} transfer_from="React.js" />
            <.estimate_bar minutes={1782} base_minutes={1980} />
            <.estimate_bar
              minutes={1254}
              base_minutes={1786}
              discount={0.22}
              transfer_from="Next.js"
              progress={600}
            />
          </div>
        </.guide_section>

        <.guide_section title="Step cards">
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
              origin={:added}
              reasons={["Goal requires it", "Prerequisite of Phoenix, Ecto, OTP"]}
              state={:current}
            >
              <:actions>
                <.button variant="primary" size="sm">Done</.button>
                <.button size="sm">Log 20 min</.button>
                <.button variant="ghost" size="sm">Skip, I know it</.button>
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
            <.step_card
              id="sg-step-done"
              position={1}
              name="SQL"
              from={1}
              to={2}
              minutes={432}
              base_minutes={480}
              state={:done}
            />
            <.step_card
              id="sg-step-skipped"
              name="Functional Programming"
              from={0}
              to={1}
              minutes={54}
              base_minutes={120}
              state={:skipped}
            />
          </div>
        </.guide_section>

        <.guide_section title="Budget meter and progress">
          <div class="max-w-xl space-y-8">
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
            <.progress_bar value={2} max={11} label="Steps done" />
            <div class="grid grid-cols-3 gap-4">
              <.stat label="to go">151 h</.stat>
              <.stat label="finish" detail="Steady pace">8 Jul</.stat>
              <.stat label="steps done">2 of 11</.stat>
            </div>
          </div>
        </.guide_section>

        <.guide_section title="Pace switcher">
          <.segmented id="sg-pace" label="Pace" event="pace" selected={@pace} class="max-w-md">
            <:option value="sprint" detail="28 Apr">Sprint</:option>
            <:option value="steady" detail="8 Jul">Steady</:option>
            <:option value="gentle" detail="30 Nov">Gentle</:option>
          </.segmented>
        </.guide_section>

        <.guide_section title="Timeline">
          <.timeline id="sg-timeline" class="max-w-md">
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
              <p class="font-medium text-ink-muted">Functional Programming</p>
              <p class="text-sm text-ink-faint">You know it</p>
            </:item>
          </.timeline>
        </.guide_section>

        <.guide_section title="Replan diff">
          <.panel class="max-w-md p-5">
            <.diff_list diff={@diff} names={@names} />
          </.panel>
        </.guide_section>

        <.guide_section title="Panels, toasts, empty and loading states">
          <div class="grid gap-4 md:grid-cols-2">
            <.panel tone="today" class="p-5">
              <p class="font-display text-lg font-semibold">Today's session</p>
              <p class="text-sm text-ink-muted">A panel with the sunrise edge.</p>
            </.panel>
            <.panel tone="sunk" class="p-5">
              <p class="font-display text-lg font-semibold">Sunk panel</p>
              <p class="text-sm text-ink-muted">For secondary content.</p>
            </.panel>
            <.toast kind={:success} title="Step done">Next up: ExUnit, 20 minutes.</.toast>
            <.toast kind={:warn} title="Over budget">
              Steady pace finishes 8 days after the deadline.
            </.toast>
            <.toast kind={:info}>Path updated to version 3.</.toast>
            <.toast kind={:error} title="Couldn't save">Pick at least one study day.</.toast>
            <.empty_state title="No path yet" icon="hero-map">
              Set a goal and uform plans the steps.
              <:actions><.button variant="primary">Set a goal</.button></:actions>
            </.empty_state>
            <.panel class="p-5"><.skeleton lines={4} /></.panel>
          </div>
        </.guide_section>

        <.guide_section title="Sheet">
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

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp guide_section(assigns) do
    ~H"""
    <section>
      <h2 class="mb-4 border-b border-line pb-2 font-display text-lg font-semibold text-ink">
        {@title}
      </h2>
      {render_slot(@inner_block)}
    </section>
    """
  end
end
