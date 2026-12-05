defmodule UformWeb.UformComponents do
  @moduledoc """
  uform's own domain components, built on the tokens in `assets/css/app.css`
  (direction and rules: `docs/design.md`). Every component is shown in every
  state on the dev-only style guide, `/dev/styleguide`.

  The signature piece is `estimate_bar/1`: a step's baseline time as a track,
  the real estimate as a solid fill, and the time that known skills save as
  sunrise hatching, so "skip what you know" is visible at a glance.
  """
  use Phoenix.Component
  use Gettext, backend: UformWeb.Gettext
  use UformWeb, :verified_routes

  import UformWeb.CoreComponents, only: [button: 1, icon: 1, error: 1, translate_error: 1]

  alias Phoenix.LiveView.JS
  alias UformWeb.Format

  ## Layout primitives

  @doc """
  A surface for one block of content. `tone="today"` marks the one thing to
  do now with a sunrise edge; `tone="sunk"` recesses secondary content.
  """
  attr :id, :string, default: nil
  attr :tone, :string, default: "plain", values: ~w(plain today sunk)
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <section
      id={@id}
      class={[
        "rounded-card",
        @tone == "plain" && "border border-line bg-surface",
        @tone == "today" &&
          "border border-line bg-surface shadow-raise border-l-[6px] border-l-sun",
        @tone == "sunk" && "bg-sunk",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc """
  A small inline label. Tones: `neutral`, `primary` (done, on track),
  `sun` (saved time, today), `warn` (over budget), `danger`, `ai`.
  """
  attr :tone, :string, default: "neutral", values: ~w(neutral primary sun warn danger ai)
  attr :icon, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def tag(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-xs font-medium whitespace-nowrap",
        tag_tone(@tone),
        @class
      ]}
      {@rest}
    >
      <.icon :if={@icon} name={@icon} class="size-3.5 shrink-0" />
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp tag_tone("neutral"), do: "bg-sunk text-ink-muted"
  defp tag_tone("primary"), do: "bg-primary-soft text-primary-soft-ink"
  defp tag_tone("sun"), do: "bg-sun-soft text-sun-soft-ink"
  defp tag_tone("warn"), do: "bg-warn-soft text-warn-soft-ink"
  defp tag_tone("danger"), do: "bg-danger-soft text-danger-soft-ink"
  defp tag_tone("ai"), do: "bg-ai-soft text-ai-soft-ink"

  @doc """
  A figure with its label: rounded numerals, label underneath.
  """
  attr :id, :string, default: nil
  attr :label, :string, required: true
  attr :detail, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def stat(assigns) do
    ~H"""
    <div id={@id} class={["min-w-0", @class]}>
      <p class="font-display text-2xl font-bold tabular-nums tracking-tight text-ink">
        {render_slot(@inner_block)}
      </p>
      <p class="text-sm text-ink-muted">{@label}</p>
      <p :if={@detail} class="mt-0.5 text-xs text-ink-faint">{@detail}</p>
    </div>
    """
  end

  @doc """
  A labelled group around a custom control (level picker, day picker):
  a `fieldset` with a legend, optional hint and the field's errors.
  """
  attr :label, :string, required: true
  attr :hint, :string, default: nil
  attr :errors, :list, default: []
  attr :class, :any, default: "mb-6"
  attr :rest, :global
  slot :inner_block, required: true

  def field(assigns) do
    ~H"""
    <fieldset class={@class} {@rest}>
      <legend class="mb-1.5 text-sm font-medium text-ink">{@label}</legend>
      <p :if={@hint} class="-mt-1 mb-2 text-xs text-ink-muted">{@hint}</p>
      {render_slot(@inner_block)}
      <.error :for={msg <- @errors}>{msg}</.error>
    </fieldset>
    """
  end

  ## Skill levels

  @doc """
  Picks a level from 0 (none) to 4 (expert) with native radios, so arrow
  keys work. Each option shows its level as rising bars plus the word for it.

  Pass `field` from a form, or `name` and `value`. `min` hides the lower
  levels (targets start at 1).
  """
  attr :id, :string, required: true
  attr :field, Phoenix.HTML.FormField, default: nil
  attr :name, :string, default: nil
  attr :value, :any, default: nil
  attr :label, :string, default: nil
  attr :min, :integer, default: 0
  attr :size, :string, default: "md", values: ~w(sm md)
  attr :disabled, :boolean, default: false
  attr :rest, :global

  def level_picker(assigns) do
    assigns =
      case assigns.field do
        %Phoenix.HTML.FormField{} = f ->
          assigns
          |> assign(:name, assigns.name || f.name)
          |> assign(:value, if(is_nil(assigns.value), do: f.value, else: assigns.value))

        nil ->
          assigns
      end

    assigns = assign(assigns, :current, to_level(assigns.value))

    ~H"""
    <div
      id={@id}
      role="radiogroup"
      aria-label={@label || gettext("Level")}
      class={["grid gap-1", @min == 0 && "grid-cols-5", @min == 1 && "grid-cols-4"]}
      {@rest}
    >
      <label
        :for={level <- @min..4}
        class={[
          "group relative flex cursor-pointer flex-col items-center gap-1 rounded-control border",
          "border-line bg-surface text-ink-muted transition-colors duration-(--motion-fast)",
          "hover:border-line-strong hover:text-ink",
          "has-checked:border-primary has-checked:bg-primary-soft has-checked:text-primary-soft-ink",
          "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary",
          "has-disabled:cursor-not-allowed has-disabled:opacity-60",
          @size == "md" && "px-1 py-2",
          @size == "sm" && "px-1 py-1.5"
        ]}
        title={Format.level_hint(level)}
      >
        <input
          type="radio"
          name={@name}
          value={level}
          checked={@current == level}
          disabled={@disabled}
          class="sr-only"
        />
        <.level_bars level={level} />
        <span class={["font-medium", @size == "md" && "text-xs", @size == "sm" && "text-[0.6875rem]"]}>
          {Format.level_name(level)}
        </span>
      </label>
    </div>
    """
  end

  defp to_level(v) when is_integer(v), do: v

  defp to_level(v) when is_binary(v) do
    case Integer.parse(v) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp to_level(_), do: nil

  @doc """
  A level as four rising bars, filled up to `level`. Decorative: pair it
  with text.
  """
  attr :level, :integer, required: true
  attr :class, :any, default: nil

  def level_bars(assigns) do
    ~H"""
    <span class={["inline-flex h-3.5 items-end gap-[2px]", @class]} aria-hidden="true">
      <span
        :for={n <- 1..4}
        class={[
          "w-[3px] rounded-full",
          n <= @level && "bg-current",
          n > @level && "bg-current opacity-25"
        ]}
        style={"height: #{n * 25}%"}
      />
    </span>
    """
  end

  @doc """
  A level change, "aware → proficient", with bars for quick scanning.
  """
  attr :from, :integer, required: true
  attr :to, :integer, required: true
  attr :class, :any, default: nil

  def level_change(assigns) do
    ~H"""
    <span class={["inline-flex items-center gap-1.5 text-sm text-ink-muted", @class]}>
      <.level_bars level={@from} />
      <span>{Format.level_name(@from)}</span>
      <.icon name="hero-arrow-long-right-mini" class="size-4 text-ink-faint" />
      <.level_bars level={@to} class="text-primary" />
      <span class="font-medium text-ink">{Format.level_name(@to)}</span>
    </span>
    """
  end

  ## Skills

  @doc """
  A skill as a pill: its name, optional level, where it comes from
  (`origin` `:added` is "added to the kit graph", `:user` a custom skill,
  `:ai` added by the coach) and an optional action such as remove.

  Tones: `default`, `known` (you have it), `gap` (to learn), `excluded`
  (removed from the plan, struck through).
  """
  attr :id, :string, default: nil
  attr :name, :string, required: true
  attr :level, :integer, default: nil
  attr :origin, :atom, default: :kit
  attr :tone, :string, default: "default", values: ~w(default known gap excluded)
  attr :class, :any, default: nil
  attr :rest, :global
  slot :action

  def skill_chip(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "inline-flex max-w-full items-center gap-2 rounded-full border py-1 pr-1 pl-3 text-sm",
        @action == [] && "pr-3",
        @tone == "default" && "border-line bg-surface text-ink",
        @tone == "known" && "border-primary/30 bg-primary-soft text-primary-soft-ink",
        @tone == "gap" && "border-line-strong/60 bg-surface text-ink",
        @tone == "excluded" && "border-dashed border-line-strong/60 bg-transparent text-ink-faint",
        @class
      ]}
      {@rest}
    >
      <span class={["truncate font-medium", @tone == "excluded" && "line-through"]}>{@name}</span>
      <span :if={@level} class="inline-flex items-center gap-1 text-xs opacity-80">
        <.level_bars level={@level} />
        <span class="sr-only">{gettext("level")} {@level}</span>
        <span aria-hidden="true">{Format.level_name(@level)}</span>
      </span>
      <.origin_tag origin={@origin} />
      {render_slot(@action)}
    </span>
    """
  end

  @doc "Says where a skill comes from, when it isn't the kit graph."
  attr :origin, :atom, required: true

  def origin_tag(%{origin: origin} = assigns) when origin in [:kit, nil], do: ~H""

  def origin_tag(assigns) do
    ~H"""
    <span
      class={[
        "rounded-full px-1.5 text-[0.6875rem] font-medium leading-4 whitespace-nowrap",
        @origin == :added && "bg-sun-soft text-sun-soft-ink",
        @origin == :user && "bg-sunk text-ink-muted",
        @origin == :ai && "bg-ai-soft text-ai-soft-ink"
      ]}
      title={origin_title(@origin)}
    >
      {origin_label(@origin)}
    </span>
    """
  end

  defp origin_label(:added), do: gettext("added")
  defp origin_label(:user), do: gettext("custom")
  defp origin_label(:ai), do: gettext("AI")

  defp origin_title(:added), do: gettext("Added to the kit graph by uform")
  defp origin_title(:user), do: gettext("A skill you added")
  defp origin_title(:ai), do: gettext("Added by the coach")

  ## Estimates and steps

  @doc """
  The signature estimate bar. The track is the baseline time
  (`base_minutes`); the solid fill is the real estimate (`minutes`); the
  hatched part is the time known skills and experience save. `progress`
  (minutes already studied) darkens the start of the fill.

  The text beside it carries the same information, so the bar itself is
  decorative for screen readers: once study has started it says what is
  left ("11.4 h left of 11.8 h"), and an `experience_factor` other than 1.0
  shows as a tag ("−10% for experience").
  """
  attr :id, :string, default: nil
  attr :minutes, :integer, required: true
  attr :base_minutes, :integer, required: true
  attr :progress, :integer, default: 0
  attr :discount, :float, default: 0.0
  attr :transfer_from, :string, default: nil, doc: "display name of the source skill"
  attr :experience_factor, :float, default: 1.0, doc: "how years of experience scale the estimate"
  attr :show_label, :boolean, default: true
  attr :class, :any, default: nil

  def estimate_bar(assigns) do
    track = max(max(assigns.base_minutes, assigns.minutes), 1)
    saved = max(assigns.base_minutes - assigns.minutes, 0)

    assigns =
      assign(assigns,
        est_pct: pct(assigns.minutes, track),
        saved_pct: pct(saved, track),
        progress_pct: pct(min(assigns.progress, assigns.minutes), track),
        saved: saved,
        estimate: estimate_label(assigns.minutes, assigns.progress),
        experience: experience_label(assigns.experience_factor)
      )

    ~H"""
    <div id={@id} class={["min-w-0", @class]}>
      <div class="relative flex h-2.5 w-full overflow-hidden rounded-full bg-sunk" aria-hidden="true">
        <span class="relative h-full bg-primary/75" style={"width: #{@est_pct}%"}>
          <span
            :if={@progress_pct > 0}
            class="absolute inset-y-0 left-0 bg-primary"
            style={"width: #{@progress_pct / max(@est_pct, 1) * 100}%"}
          />
        </span>
        <span
          :if={@saved_pct > 0}
          class="hatch-saved h-full border-l-2 border-surface"
          style={"width: #{@saved_pct}%"}
        />
      </div>
      <p :if={@show_label} class="mt-1.5 flex flex-wrap items-baseline gap-x-2 gap-y-0.5 text-sm">
        <span class="font-display font-semibold tabular-nums text-ink">{@estimate}</span>
        <span :if={@saved > 0} class="text-ink-muted">
          <span class="sr-only">{gettext("instead of")}</span>
          <span class="tabular-nums line-through decoration-ink-faint/60">
            {Format.duration(@base_minutes)}
          </span>
        </span>
        <.tag :if={Format.discount(@discount)} tone="sun" icon="hero-bolt-mini">
          {Format.discount(@discount)}{if @transfer_from,
            do: " " <> gettext("from %{skill}", skill: @transfer_from)}
        </.tag>
        <.tag
          :if={@experience}
          tone="neutral"
          title={gettext("Estimates scale with your years as a developer")}
        >
          {@experience}
        </.tag>
      </p>
    </div>
    """
  end

  defp estimate_label(minutes, progress) when progress > 0 do
    gettext("%{left} left of %{total}",
      left: Format.duration(max(minutes - progress, 0)),
      total: Format.duration(minutes)
    )
  end

  defp estimate_label(minutes, _progress), do: Format.duration(minutes)

  # "−10% for experience", "+20% while you're new to the field", or nil.
  defp experience_label(factor) when is_number(factor) do
    percent = round(abs(factor - 1.0) * 100)

    cond do
      percent == 0 -> nil
      factor < 1.0 -> gettext("−%{percent}% for experience", percent: percent)
      true -> gettext("+%{percent}% while you're new to the field", percent: percent)
    end
  end

  defp experience_label(_factor), do: nil

  defp pct(_part, 0), do: 0
  defp pct(part, whole), do: Float.round(part / whole * 100, 2)

  @doc """
  One step of a learning path: its place in the order, the skill and level
  change, the estimate bar, why it's needed, and actions.

  `state` is `:current` (today's step, sunrise edge), `:pending`, `:done`
  (struck count, check mark) or `:skipped` ("you know it").
  """
  attr :id, :string, required: true
  attr :position, :integer, default: nil
  attr :name, :string, required: true
  attr :from, :integer, required: true
  attr :to, :integer, required: true
  attr :minutes, :integer, required: true
  attr :base_minutes, :integer, required: true
  attr :progress, :integer, default: 0
  attr :discount, :float, default: 0.0
  attr :transfer_from, :string, default: nil
  attr :transfer_note, :string, default: nil
  attr :experience_factor, :float, default: 1.0
  attr :reasons, :list, default: [], doc: "plain-language reasons, e.g. \"Goal requires it\""
  attr :importance, :atom, default: :core
  attr :origin, :atom, default: :kit
  attr :state, :atom, default: :pending, values: [:current, :pending, :done, :skipped]
  attr :class, :any, default: nil
  slot :actions
  slot :inner_block

  def step_card(assigns) do
    ~H"""
    <article
      id={@id}
      class={[
        "rounded-card border bg-surface p-4 transition-colors sm:p-5",
        @state == :current && "border-line border-l-[6px] border-l-sun shadow-raise",
        @state == :pending && "border-line",
        @state in [:done, :skipped] && "border-line/70 bg-surface/60",
        @class
      ]}
      aria-current={@state == :current && "step"}
    >
      <div class="flex items-start gap-3">
        <span class={[
          "mt-0.5 flex size-7 shrink-0 items-center justify-center rounded-full font-display text-sm font-bold tabular-nums",
          @state == :current && "bg-sun text-sun-ink",
          @state == :pending && "bg-sunk text-ink-muted",
          @state == :done && "bg-primary text-primary-ink",
          @state == :skipped && "border border-dashed border-line-strong text-ink-faint"
        ]}>
          <%= cond do %>
            <% @state == :done -> %>
              <.icon name="hero-check-mini" class="size-4" />
              <span class="sr-only">{gettext("Done")}</span>
            <% @state == :skipped -> %>
              <.icon name="hero-forward-mini" class="size-4" />
              <span class="sr-only">{gettext("Skipped")}</span>
            <% true -> %>
              {@position}
          <% end %>
        </span>
        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
            <h3 class={[
              "font-display text-lg font-semibold tracking-tight text-ink",
              @state in [:done, :skipped] && "text-ink-muted"
            ]}>
              {@name}
            </h3>
            <.origin_tag origin={@origin} />
            <.tag :if={@importance == :recommended} tone="neutral">{gettext("optional")}</.tag>
            <.tag :if={@state == :skipped} tone="primary">{gettext("you know it")}</.tag>
          </div>
          <.level_change from={@from} to={@to} class="mt-1" />
          <.estimate_bar
            :if={@state != :skipped}
            minutes={@minutes}
            base_minutes={@base_minutes}
            progress={@progress}
            discount={@discount}
            transfer_from={@transfer_from}
            experience_factor={@experience_factor}
            class="mt-3"
          />
          <p :if={@transfer_note && @state != :done} class="mt-2 text-sm text-ink-muted text-pretty">
            {@transfer_note}
          </p>
          <ul
            :if={@reasons != [] && @state not in [:done]}
            class="mt-2 space-y-0.5 text-sm text-ink-muted"
          >
            <li :for={reason <- @reasons} class="flex items-start gap-1.5">
              <.icon name="hero-link-mini" class="mt-0.5 size-3.5 shrink-0 text-ink-faint" />
              <span>{reason}</span>
            </li>
          </ul>
          {render_slot(@inner_block)}
          <div :if={@actions != []} class="mt-4 flex flex-wrap items-center gap-2">
            {render_slot(@actions)}
          </div>
        </div>
      </div>
    </article>
    """
  end

  ## Budget and progress

  @doc """
  A linear progress bar with an accessible value.
  """
  attr :id, :string, default: nil
  attr :value, :integer, required: true
  attr :max, :integer, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil

  def progress_bar(assigns) do
    assigns = assign(assigns, :pct, pct(min(assigns.value, assigns.max), max(assigns.max, 1)))

    ~H"""
    <div
      id={@id}
      role="progressbar"
      aria-label={@label}
      aria-valuemin="0"
      aria-valuemax={@max}
      aria-valuenow={@value}
      class={["h-2 w-full overflow-hidden rounded-full bg-sunk", @class]}
    >
      <div
        class="h-full rounded-full bg-primary transition-[width] duration-(--motion-slow) ease-out-soft"
        style={"width: #{@pct}%"}
      />
    </div>
    """
  end

  @doc """
  Shows whether the path fits the time budget: a line from `today` to the
  `deadline` with the finish date marked on it. Past the deadline the
  overflow turns amber and says by how much. Without a deadline it shows
  the finish date alone.
  """
  attr :id, :string, default: nil
  attr :today, Date, required: true
  attr :finish_on, Date, default: nil
  attr :deadline, Date, default: nil
  attr :remaining_minutes, :integer, required: true
  attr :class, :any, default: nil

  def budget_meter(assigns) do
    assigns = assign(assigns, budget_numbers(assigns.today, assigns.finish_on, assigns.deadline))

    ~H"""
    <div id={@id} class={["min-w-0", @class]}>
      <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <p class="text-sm text-ink-muted">
          <span class="font-display text-lg font-semibold tabular-nums text-ink">
            {Format.duration(@remaining_minutes)}
          </span>
          {gettext("to go, finishing")}
          <span class="font-semibold text-ink">{Format.date(@finish_on, @today)}</span>
        </p>
        <%= cond do %>
          <% is_nil(@deadline) -> %>
            <.tag tone="neutral">{gettext("no deadline")}</.tag>
          <% @over_days > 0 -> %>
            <.tag tone="warn" icon="hero-exclamation-triangle-mini">
              {gettext("over by %{days}", days: Format.days(@over_days))}
            </.tag>
          <% true -> %>
            <.tag tone="primary" icon="hero-check-mini">
              {gettext("fits, %{days} to spare", days: Format.days(@spare_days))}
            </.tag>
        <% end %>
      </div>
      <div :if={@deadline} class="relative mt-3" aria-hidden="true">
        <div class="flex h-2 w-full overflow-hidden rounded-full bg-sunk">
          <span
            class={["h-full", @over_days > 0 && "bg-primary/75", @over_days == 0 && "bg-primary"]}
            style={"width: #{@fill_pct}%"}
          />
          <span
            :if={@over_days > 0}
            class="h-full bg-warn-soft-ink/70"
            style={"width: #{@over_pct}%"}
          />
        </div>
        <span
          class="absolute -top-1 h-4 w-0.5 rounded-full bg-ink"
          style={"left: calc(#{@deadline_pct}% - 1px)"}
        />
      </div>
      <div :if={@deadline} class="mt-1.5 flex justify-between text-xs text-ink-faint">
        <span>{gettext("Today")}</span>
        <span>{gettext("Deadline %{date}", date: Format.date(@deadline, @today))}</span>
      </div>
    </div>
    """
  end

  # Scale: the later of deadline and finish date is 100%.
  defp budget_numbers(_today, _finish_on, nil),
    do: %{over_days: 0, spare_days: 0, fill_pct: 0, over_pct: 0, deadline_pct: 100}

  defp budget_numbers(today, nil, deadline), do: budget_numbers(today, today, deadline)

  defp budget_numbers(today, finish_on, deadline) do
    to_deadline = max(Date.diff(deadline, today), 0)
    to_finish = max(Date.diff(finish_on, today), 0)
    span = max(max(to_deadline, to_finish), 1)
    over = max(to_finish - to_deadline, 0)

    %{
      over_days: over,
      spare_days: max(to_deadline - to_finish, 0),
      fill_pct: pct(min(to_finish, to_deadline), span),
      over_pct: pct(over, span),
      deadline_pct: pct(to_deadline, span)
    }
  end

  ## Coach (LLM) status

  @doc """
  Says where a block of coach text came from. `:ai` fresh from the model,
  `:cached` a stored earlier answer, `:fallback` a deterministic stand-in
  after a failed call (with the `reason`), `:loading` while the call runs.
  """
  attr :id, :string, default: nil
  attr :status, :atom, required: true, values: [:ai, :cached, :fallback, :loading]
  attr :reason, :string, default: nil
  attr :label, :string, default: nil

  def ai_badge(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-xs font-medium",
        @status == :ai && "bg-ai-soft text-ai-soft-ink",
        @status == :cached && "bg-sunk text-ink-muted",
        @status == :fallback && "bg-warn-soft text-warn-soft-ink",
        @status == :loading && "bg-sunk text-ink-muted"
      ]}
      title={@reason}
      role="status"
    >
      <%= case @status do %>
        <% :ai -> %>
          <.icon name="hero-sparkles-mini" class="size-3.5" />
          {@label || gettext("AI")}
        <% :cached -> %>
          <.icon name="hero-archive-box-mini" class="size-3.5" />
          {@label || gettext("Saved answer")}
        <% :fallback -> %>
          <.icon name="hero-shield-check-mini" class="size-3.5" />
          {@label || gettext("Standard notes")}
          <span :if={@reason} class="font-normal opacity-80">({@reason})</span>
        <% :loading -> %>
          <.icon name="hero-arrow-path-mini" class="size-3.5 motion-safe:animate-spin" />
          {@label || gettext("Thinking")}
      <% end %>
    </span>
    """
  end

  ## Replans

  @doc """
  What a replan changed, from a stored path `diff`
  (`%{"added", "removed", "moved", "delta_minutes", "delta_finish_days",
  "budget_changed"}`): three groups of steps, the change in hours and finish
  date, and a note when the version was planned with a changed week. Diffs
  stored before `"budget_changed"` existed lack the key and render without
  the note. `names` maps skill keys to display names.
  """
  attr :id, :string, default: nil
  attr :diff, :map, required: true
  attr :names, :map, default: %{}
  attr :class, :any, default: nil

  def diff_list(assigns) do
    groups =
      for {key, title, icon, tone} <- [
            {"added", gettext("Added"), "hero-plus-mini", "text-primary"},
            {"removed", gettext("Removed"), "hero-minus-mini", "text-danger"},
            {"moved", gettext("Moved"), "hero-arrows-up-down-mini", "text-ink-muted"}
          ],
          (items = Map.get(assigns.diff, key, [])) != [],
          do: %{key: key, title: title, icon: icon, tone: tone, items: items}

    assigns = assign(assigns, :groups, groups)

    ~H"""
    <div id={@id} class={["space-y-3", @class]}>
      <div class="flex flex-wrap gap-2">
        <.tag tone={delta_tone(@diff["delta_minutes"])} icon="hero-clock-mini">
          {Format.signed_duration(@diff["delta_minutes"] || 0)}
        </.tag>
        <.tag tone={delta_tone(@diff["delta_finish_days"])} icon="hero-calendar-mini">
          {Format.days_shift(@diff["delta_finish_days"])}
        </.tag>
      </div>
      <p :if={@groups == []} class="text-sm text-ink-muted">
        {gettext("Same steps in the same order.")}
      </p>
      <p :if={@diff["budget_changed"] == true} class="text-sm text-ink-muted">
        {gettext("Planned with your updated week or deadline.")}
      </p>
      <div :for={group <- @groups} class="text-sm">
        <p class="mb-1 font-medium text-ink">{group.title}</p>
        <ul class="space-y-1">
          <li :for={item <- group.items} class="flex items-center gap-2 text-ink-muted">
            <.icon name={group.icon} class={["size-4 shrink-0", group.tone]} />
            <span class="text-ink">{Map.get(@names, item["key"], item["key"])}</span>
            <span>{gettext("to")} {Format.level_name(item["to"])}</span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  defp delta_tone(n) when is_integer(n) and n > 0, do: "warn"
  defp delta_tone(n) when is_integer(n) and n < 0, do: "primary"
  defp delta_tone(_), do: "neutral"

  ## Timeline

  @doc """
  A vertical timeline. Each `:item` has a `state` (`:done`, `:current`,
  `:pending` or `:skipped`) that colours its node and the line after it.
  """
  attr :id, :string, required: true
  attr :class, :any, default: nil

  slot :item, required: true do
    attr :id, :string
    attr :state, :atom
  end

  def timeline(assigns) do
    ~H"""
    <ol id={@id} class={["relative", @class]}>
      <li :for={item <- @item} id={item[:id]} class="group relative flex gap-4 pb-6 last:pb-0">
        <span
          class={[
            "absolute top-7 bottom-0 left-[0.6875rem] w-0.5 group-last:hidden",
            item[:state] == :done && "bg-primary",
            item[:state] != :done && "bg-line"
          ]}
          aria-hidden="true"
        />
        <span
          class={[
            "relative z-[1] mt-1.5 flex size-6 shrink-0 items-center justify-center rounded-full border-2",
            item[:state] == :done && "border-primary bg-primary text-primary-ink",
            item[:state] == :current && "border-sun bg-sun text-sun-ink",
            item[:state] in [:pending, nil] && "border-line-strong bg-surface",
            item[:state] == :skipped && "border-dashed border-line-strong bg-canvas"
          ]}
          aria-hidden="true"
        >
          <.icon :if={item[:state] == :done} name="hero-check-micro" class="size-3.5" />
          <span :if={item[:state] == :current} class="size-2 rounded-full bg-sun-ink" />
        </span>
        <div class="min-w-0 flex-1">{render_slot(item)}</div>
      </li>
    </ol>
    """
  end

  ## Choice controls

  @doc """
  A segmented choice, for example the pace switcher. Each option is a
  button with `aria-pressed` and the id `"<id>-<value>"`; clicking sends
  `event` with the option's value as `"option"` (a button's own `value`
  would win over `phx-value-value`, so that name is avoided).
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :event, :string, required: true
  attr :selected, :any, required: true
  attr :class, :any, default: nil

  slot :option, required: true do
    attr :value, :any, required: true
    attr :detail, :string
  end

  def segmented(assigns) do
    ~H"""
    <div
      id={@id}
      role="group"
      aria-label={@label}
      class={["grid auto-cols-fr grid-flow-col gap-1 rounded-card bg-sunk p-1", @class]}
    >
      <button
        :for={opt <- @option}
        id={"#{@id}-#{opt.value}"}
        type="button"
        phx-click={@event}
        phx-value-option={opt.value}
        aria-pressed={to_string(to_string(opt.value) == to_string(@selected))}
        class={[
          "flex min-w-0 flex-col items-center rounded-[calc(var(--radius-card)-0.25rem)] px-2 py-2 text-sm",
          "transition-[background-color,color,box-shadow] duration-(--motion-fast) ease-out-soft",
          "aria-pressed:bg-surface aria-pressed:text-ink aria-pressed:shadow-raise",
          "text-ink-muted hover:text-ink"
        ]}
      >
        <span class="font-semibold">{render_slot(opt)}</span>
        <span :if={opt[:detail]} class="truncate text-xs tabular-nums">{opt.detail}</span>
      </button>
    </div>
    """
  end

  @doc """
  Picks study days (ISO 1 = Monday .. 7 = Sunday) as toggle chips backed by
  checkboxes, posting `name[]` values.
  """
  attr :id, :string, required: true
  attr :field, Phoenix.HTML.FormField, required: true

  def day_picker(assigns) do
    assigns =
      assign(assigns,
        selected: Enum.map(assigns.field.value || [], &to_level/1),
        errors:
          if(Phoenix.Component.used_input?(assigns.field),
            do: Enum.map(assigns.field.errors, &translate_error/1),
            else: []
          )
      )

    ~H"""
    <div id={@id}>
      <input type="hidden" name={@field.name <> "[]"} value="" />
      <div class="flex flex-wrap gap-1.5">
        <label
          :for={day <- 1..7}
          class={[
            "flex h-11 min-w-12 cursor-pointer items-center justify-center rounded-control border px-2 text-sm font-medium",
            "border-line bg-surface text-ink-muted transition-colors duration-(--motion-fast)",
            "hover:border-line-strong hover:text-ink",
            "has-checked:border-primary has-checked:bg-primary has-checked:text-primary-ink",
            "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary"
          ]}
        >
          <input
            type="checkbox"
            name={@field.name <> "[]"}
            value={day}
            checked={day in @selected}
            class="sr-only"
          />
          {Format.weekday(day)}
        </label>
      </div>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  ## Overlays and feedback

  @doc """
  A modal sheet: a bottom sheet on phones, a centred dialog on wider
  screens. Focus is trapped inside, Escape and clicking outside close it.

      <.sheet id="add-skill" show={@adding?} on_cancel={JS.push("close_add")}>
        <:title>Add a skill</:title>
        ...
      </.sheet>
  """
  attr :id, :string, required: true
  attr :show, :boolean, default: false
  attr :on_cancel, JS, default: %JS{}
  slot :title, required: true
  slot :inner_block, required: true
  slot :actions

  def sheet(assigns) do
    ~H"""
    <div
      id={@id}
      phx-mounted={@show && show_sheet(@id)}
      phx-remove={hide_sheet(@id)}
      data-cancel={JS.exec(@on_cancel, "phx-remove")}
      class="relative z-50 hidden"
    >
      <div
        id={"#{@id}-bg"}
        class="fixed inset-0 bg-ink/40 backdrop-blur-[2px] transition-opacity"
        aria-hidden="true"
      />
      <div
        class="fixed inset-0 overflow-y-auto"
        aria-labelledby={"#{@id}-title"}
        role="dialog"
        aria-modal="true"
        tabindex="0"
      >
        <div class="flex min-h-full items-end justify-center sm:items-center sm:p-6">
          <.focus_wrap
            id={"#{@id}-container"}
            phx-window-keydown={JS.exec("data-cancel", to: "##{@id}")}
            phx-key="escape"
            phx-click-away={JS.exec("data-cancel", to: "##{@id}")}
            class={[
              "relative w-full max-w-lg rounded-t-sheet bg-surface p-5 shadow-float sm:rounded-sheet sm:p-6",
              "max-h-[92dvh] overflow-y-auto"
            ]}
          >
            <div class="mx-auto mb-4 h-1 w-10 rounded-full bg-line sm:hidden" aria-hidden="true" />
            <div class="mb-4 flex items-start justify-between gap-4">
              <h2 id={"#{@id}-title"} class="font-display text-xl font-bold tracking-tight text-ink">
                {render_slot(@title)}
              </h2>
              <button
                type="button"
                phx-click={JS.exec("data-cancel", to: "##{@id}")}
                class="-m-1.5 rounded-control p-1.5 text-ink-faint hover:bg-sunk hover:text-ink"
                aria-label={gettext("Close")}
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>
            <div id={"#{@id}-content"}>{render_slot(@inner_block)}</div>
            <div
              :if={@actions != []}
              class="mt-6 flex flex-col-reverse gap-2 sm:flex-row sm:justify-end"
            >
              {render_slot(@actions)}
            </div>
          </.focus_wrap>
        </div>
      </div>
    </div>
    """
  end

  @doc "Opens a `sheet/1` by id."
  def show_sheet(js \\ %JS{}, id) when is_binary(id) do
    js
    |> JS.show(to: "##{id}")
    |> JS.show(
      to: "##{id}-bg",
      time: 200,
      transition: {"transition-opacity ease-out-soft duration-200", "opacity-0", "opacity-100"}
    )
    |> JS.show(
      to: "##{id}-container",
      time: 240,
      transition:
        {"transition-all ease-out-soft duration-240",
         "opacity-0 translate-y-6 sm:translate-y-2 sm:scale-[0.98]",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
    |> JS.add_class("overflow-hidden", to: "body")
    |> JS.focus_first(to: "##{id}-content")
  end

  @doc "Closes a `sheet/1` by id."
  def hide_sheet(js \\ %JS{}, id) do
    js
    |> JS.hide(
      to: "##{id}-bg",
      time: 160,
      transition: {"transition-opacity ease-in-soft duration-150", "opacity-100", "opacity-0"}
    )
    |> JS.hide(
      to: "##{id}-container",
      time: 160,
      transition:
        {"transition-all ease-in-soft duration-150", "opacity-100 translate-y-0",
         "opacity-0 translate-y-4"}
    )
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("overflow-hidden", to: "body")
    |> JS.pop_focus()
  end

  @doc """
  An in-page confirmation that something happened, for example "Step
  done". Flash messages use the same look through `flash/1`.
  """
  attr :id, :string, default: nil
  attr :kind, :atom, default: :info, values: [:info, :success, :warn, :error]
  attr :title, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def toast(assigns) do
    ~H"""
    <div
      id={@id}
      role={if @kind == :error, do: "alert", else: "status"}
      class={[
        "flex items-start gap-3 rounded-card border px-4 py-3 text-sm motion-safe:animate-rise",
        @kind == :info && "border-line bg-surface text-ink",
        @kind == :success && "border-primary/30 bg-primary-soft text-primary-soft-ink",
        @kind == :warn && "border-warn-soft-ink/20 bg-warn-soft text-warn-soft-ink",
        @kind == :error && "border-danger/30 bg-danger-soft text-danger-soft-ink",
        @class
      ]}
    >
      <.icon name={toast_icon(@kind)} class="mt-0.5 size-5 shrink-0" />
      <div class="min-w-0">
        <p :if={@title} class="font-semibold">{@title}</p>
        <div class="text-pretty">{render_slot(@inner_block)}</div>
      </div>
    </div>
    """
  end

  defp toast_icon(:info), do: "hero-information-circle-mini"
  defp toast_icon(:success), do: "hero-check-circle-mini"
  defp toast_icon(:warn), do: "hero-exclamation-triangle-mini"
  defp toast_icon(:error), do: "hero-exclamation-circle-mini"

  @doc """
  Placeholder blocks while something loads. `lines` text lines, or a
  block of `class` size.
  """
  attr :lines, :integer, default: 3
  attr :class, :any, default: nil
  attr :label, :string, default: "Loading"

  def skeleton(assigns) do
    ~H"""
    <div class={["space-y-2", @class]} role="status" aria-label={@label} aria-busy="true">
      <div
        :for={n <- 1..@lines}
        class="skeleton h-3.5"
        style={"width: #{if n == @lines and @lines > 1, do: 60, else: 100}%"}
      />
    </div>
    """
  end

  @doc """
  What to show when there is nothing yet, with the one action that fixes it.
  """
  attr :id, :string, default: nil
  attr :icon, :string, default: "hero-sparkles"
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block
  slot :actions

  def empty_state(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "flex flex-col items-center rounded-card border border-dashed border-line-strong/50 px-6 py-10 text-center",
        @class
      ]}
    >
      <span class="mb-3 flex size-11 items-center justify-center rounded-full bg-sun-soft text-sun-soft-ink">
        <.icon name={@icon} class="size-6" />
      </span>
      <h2 class="font-display text-lg font-semibold text-ink">{@title}</h2>
      <div :if={@inner_block != []} class="mt-1 max-w-sm text-sm text-ink-muted text-pretty">
        {render_slot(@inner_block)}
      </div>
      <div :if={@actions != []} class="mt-5 flex flex-wrap justify-center gap-2">
        {render_slot(@actions)}
      </div>
    </div>
    """
  end

  @doc """
  The empty state of a plan screen that can't show anything yet, with the
  one action that fixes it: `:no_profile` (set up the profile), `:no_goal`
  (pick a goal) or `:no_path` (review the goal so uform plans it). Each
  keeps the ids the screens' tests use (`#no-profile` with
  `#set-up-profile`, `#no-goal` with `#pick-goal`, `#no-path` with
  `#plan-goal`). The inner block is the screen's own sentence; without one
  a general sentence shows.
  """
  attr :status, :atom, required: true, values: [:no_profile, :no_goal, :no_path]
  slot :inner_block

  def setup_needed(assigns) do
    assigns = assign(assigns, setup_copy(assigns.status))

    ~H"""
    <.empty_state id={@id} icon={@icon} title={@title}>
      {if @inner_block != [], do: render_slot(@inner_block), else: @sentence}
      <:actions>
        <.button navigate={@to} id={@action_id} variant="primary">{@action}</.button>
      </:actions>
    </.empty_state>
    """
  end

  defp setup_copy(:no_profile) do
    %{
      id: "no-profile",
      icon: "hero-user-circle",
      title: gettext("No profile yet"),
      sentence: gettext("Tell uform what you know and what you want to learn."),
      to: ~p"/profile",
      action_id: "set-up-profile",
      action: gettext("Set up your profile")
    }
  end

  defp setup_copy(:no_goal) do
    %{
      id: "no-goal",
      icon: "hero-flag",
      title: gettext("No goal yet"),
      sentence: gettext("Pick a goal and uform plans the steps."),
      to: ~p"/profile?step=goal",
      action_id: "pick-goal",
      action: gettext("Pick a goal")
    }
  end

  defp setup_copy(:no_path) do
    %{
      id: "no-path",
      icon: "hero-map",
      title: gettext("No path yet"),
      sentence: gettext("Save your goal again and uform plans the steps."),
      to: ~p"/profile?step=goal",
      action_id: "plan-goal",
      action: gettext("Review your goal")
    }
  end

  @doc """
  A remove button for a chip or row, with an accessible label. The icon is
  small, but a transparent pseudo-element makes the tap target 44 px.
  """
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(phx-click phx-value-key disabled)

  def remove_button(assigns) do
    ~H"""
    <button
      type="button"
      class="relative flex size-6 items-center justify-center rounded-full text-current opacity-60 transition-opacity after:absolute after:-inset-2.5 hover:bg-ink/10 hover:opacity-100"
      aria-label={@label}
      {@rest}
    >
      <.icon name="hero-x-mark-mini" class="size-4" />
    </button>
    """
  end
end
