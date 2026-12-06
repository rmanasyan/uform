defmodule UformWeb.UformComponents do
  @moduledoc """
  uform's own domain components, built on the tokens in `assets/css/app.css`
  (direction and rules: `docs/design.md`). Every component is shown in every
  state on the dev-only style guide, `/dev/styleguide`.

  The signature piece is `estimate_bar/1`, the transfer reading: a step's
  real estimate as a cool fill, the time that known skills save hatched in
  cool beside it, and, as readings (`reading/1`), the estimate next to its struck
  baseline with the skill the saving came from named in amber.

  Two meanings, never swapped: amber is the person (the primary action, the
  current step, today, a choice), cool is the instrument (what the planner
  measured). Ok and danger mark status and diffs only.
  """
  use Phoenix.Component
  use Gettext, backend: UformWeb.Gettext
  use UformWeb, :verified_routes

  import UformWeb.CoreComponents,
    only: [button: 1, icon: 1, error: 1, spinner: 1, translate_error: 1]

  alias Phoenix.LiveView.JS
  alias Uform.Coach.{DocLinks, Result}
  alias UformWeb.{CoachText, CoreComponents, Format}

  ## Layout primitives

  @doc """
  A surface for one block of content: `bg-surface` inside a 1px line at
  `rounded-card`. `tone="today"` marks the one thing to do now with an amber
  edge; `tone="sunk"` recesses secondary content into the well.

  Panels that sit together are one surface divided by lines: never put a
  panel, or a framed `step_card`, inside a panel.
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
        @tone == "today" && "border border-primary bg-surface",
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
  A small status label: the label face a step smaller, sentence case, inside
  a 1px line at `rounded-chip`, tinted by meaning. A tag carries state only.

  Tones: `neutral`, `primary` (the person's: amber), `sun` (today, now),
  `warn` (over budget, an amber deviation), `danger`, `ai` (coach output),
  `ok` (done, fits) and `cool` (a reading from the planner).
  """
  attr :tone, :string,
    default: "neutral",
    values: ~w(neutral primary sun warn danger ai ok cool)

  attr :icon, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def tag(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1 rounded-chip border px-1.5 py-0.5 text-xs font-medium whitespace-nowrap",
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

  defp tag_tone("neutral"), do: "border-line bg-sunk text-ink-muted"
  defp tag_tone("primary"), do: "border-current/20 bg-primary-soft text-primary-soft-ink"
  defp tag_tone("sun"), do: "border-current/20 bg-sun-soft text-sun-soft-ink"
  defp tag_tone("warn"), do: "border-current/20 bg-warn-soft text-warn-soft-ink"
  defp tag_tone("danger"), do: "border-current/20 bg-danger-soft text-danger-soft-ink"
  defp tag_tone("ai"), do: "border-current/20 bg-ai-soft text-ai-soft-ink"
  defp tag_tone("ok"), do: "border-current/20 bg-ok-soft text-ok-soft-ink"
  defp tag_tone("cool"), do: "border-current/20 bg-cool-soft text-cool-soft-ink"

  @doc """
  A figure with its label, as one term of a `<dl>`: the label in the body
  face, the figure under it as a reading (put a `reading/1` in the
  slot, so a decimal point closes up), then an optional `detail` line and
  any `extra` (a progress bar). Render it inside a `<dl>`.

      <dl class="grid grid-cols-3">
        <.stat label="To go"><.reading minutes={5952} /></.stat>
      </dl>
  """
  attr :id, :string, default: nil
  attr :label, :string, required: true
  attr :detail, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true
  slot :extra, doc: "a mark under the figure, e.g. a progress bar"

  def stat(assigns) do
    ~H"""
    <div id={@id} class={["min-w-0", @class]}>
      <dt class="text-sm text-ink-muted">{@label}</dt>
      <dd class="mt-1 text-xl leading-tight text-ink sm:text-2xl">
        {render_slot(@inner_block)}
      </dd>
      <dd :if={@detail} class="mt-1 text-sm text-ink-muted">{@detail}</dd>
      <dd :if={@extra != []} class="mt-2.5">{render_slot(@extra)}</dd>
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

  # A chosen option (a level, a day, a pace): a line-strong edge at rest; the
  # choice takes the amber edge, doubled inward (shadow-selected), on the
  # bright-amber tint, so it reads by its edge as well as its colour.
  @option_classes [
    "border-line-strong bg-surface text-ink-muted",
    "transition-[background-color,border-color,color,box-shadow,translate]",
    "duration-(--motion-fast) ease-out-soft"
  ]

  ## Skill levels

  @doc """
  Picks a level from 0 (none) to 4 (expert) with native radios, so arrow
  keys work. Each option shows its level as rising bars plus the word for it.

  Pass `field` from a form, or `name` and `value`. `min` hides the lower
  levels (targets start at 1). `size` is `md` (the default), `sm`, or
  `compact`: the word alone on a 32 px chip (44 px on phones), each chip as
  wide as its word plus an equal share of the row, for a dense row that
  sets the picker inline.

  A `field` with errors (once used) marks the group `aria-invalid`, turns
  every option's edge danger and shows what to fix under the options, tied
  to the group by `aria-describedby`; `errors` gives them without a field.
  """
  attr :id, :string, required: true
  attr :field, Phoenix.HTML.FormField, default: nil
  attr :name, :string, default: nil
  attr :value, :any, default: nil
  attr :label, :string, default: nil
  attr :min, :integer, default: 0
  attr :size, :string, default: "md", values: ~w(sm md compact)
  attr :disabled, :boolean, default: false
  attr :errors, :list, default: nil, doc: "messages to show; taken from `field` when nil"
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

    assigns =
      assign(assigns,
        current: to_level(assigns.value),
        option_classes: @option_classes,
        indexed_errors: indexed_errors(assigns.id, assigns.errors || field_errors(assigns.field))
      )

    ~H"""
    <div
      id={@id}
      role="radiogroup"
      aria-label={@label || gettext("Level")}
      aria-invalid={@indexed_errors != [] && "true"}
      aria-describedby={described_by(@indexed_errors)}
      data-size={@size}
      class={[
        "group/picker",
        if(@size == "compact", do: "flex gap-0.5 sm:gap-1", else: "grid gap-1"),
        @size != "compact" && @min == 0 && "grid-cols-5",
        @size != "compact" && @min == 1 && "grid-cols-4"
      ]}
      {@rest}
    >
      <label
        :for={level <- @min..4}
        class={[
          "relative flex cursor-pointer items-center justify-center rounded-control border",
          @option_classes,
          "hover:bg-sunk hover:text-ink active:translate-y-px",
          "has-checked:border-primary has-checked:bg-sun-soft has-checked:text-sun-soft-ink has-checked:shadow-selected",
          "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary",
          "group-aria-invalid/picker:border-danger group-aria-invalid/picker:has-focus-visible:outline-danger",
          "has-disabled:cursor-not-allowed has-disabled:opacity-55 has-disabled:active:translate-none",
          @size == "md" && "min-h-14 flex-col gap-1 px-1 py-2",
          @size == "sm" && "min-h-11 flex-col gap-1 px-1 py-1.5",
          @size == "compact" && "h-8 flex-auto px-1 whitespace-nowrap max-sm:h-11 sm:px-2"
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
        <.level_bars :if={@size != "compact"} level={level} />
        <span class="text-xs font-medium">{Format.level_name(level)}</span>
      </label>
    </div>
    <.error :for={{msg, error_id} <- @indexed_errors} id={error_id}>{msg}</.error>
    """
  end

  # A custom control's errors, once its field has been used (as input/1 does).
  defp field_errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &translate_error/1),
      else: []
  end

  defp field_errors(_field), do: []

  # Each message with the id its control points at (aria-describedby).
  defp indexed_errors(id, errors),
    do: for({msg, i} <- Enum.with_index(errors), do: {msg, CoreComponents.error_id(id, i)})

  defp described_by([]), do: nil
  defp described_by(indexed), do: Enum.map_join(indexed, " ", &elem(&1, 1))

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
    <span class={["inline-flex h-3.5 items-end gap-0.5", @class]} aria-hidden="true">
      <span
        :for={n <- 1..4}
        class={["w-[3px] bg-current", n > @level && "opacity-25"]}
        style={"height: #{n * 25}%"}
      />
    </span>
    """
  end

  @doc """
  A level change, "aware → proficient", with bars for quick scanning. A
  screen reader hears "aware to proficient".
  """
  attr :from, :integer, required: true
  attr :to, :integer, required: true
  attr :class, :any, default: nil

  def level_change(assigns) do
    ~H"""
    <span class={["inline-flex items-center gap-1.5 text-sm text-ink-muted", @class]}>
      <.level_bars level={@from} />
      <span>{Format.level_name(@from)}</span>
      <span class="sr-only">{gettext("to")}</span>
      <.icon name="hero-arrow-long-right-mini" class="size-4 text-ink-faint" />
      <.level_bars level={@to} class="text-primary" />
      <span class="font-medium text-ink">{Format.level_name(@to)}</span>
    </span>
    """
  end

  ## Skills

  @doc """
  A skill as a chip: its name, optional level, where it comes from
  (`origin`, see `origin_tag/1`) and an optional action such as remove.

  Tones: `default`, `known` (you have it: amber, the person's), `gap` (to
  learn) and `excluded` (removed from the plan, dashed and struck through).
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
        "inline-flex max-w-full items-center gap-2 rounded-chip border py-1 pl-2.5 text-sm",
        if(@action == [], do: "pr-2.5", else: "pr-1"),
        @tone == "default" && "border-line bg-surface text-ink",
        @tone == "known" && "border-current/20 bg-primary-soft text-primary-soft-ink",
        @tone == "gap" && "border-line-strong bg-surface text-ink",
        @tone == "excluded" && "border-dashed border-line-strong text-ink-faint",
        @class
      ]}
      {@rest}
    >
      <span class={["truncate font-medium", @tone == "excluded" && "line-through"]}>{@name}</span>
      <span :if={@level} class="inline-flex items-center gap-1 text-xs">
        <.level_bars level={@level} />
        <span>{Format.level_name(@level)}</span>
      </span>
      <.origin_tag origin={@origin} />
      {render_slot(@action)}
    </span>
    """
  end

  @doc """
  Says where a skill comes from when a learner can act on it: "Custom" for
  a skill they added (`:user`), "AI" for one the coach added (`:ai`).
  Skills from the kit graph (`:kit`) and those uform added to it
  (`:added`) carry no tag: "Added" is provenance a learner can't act on,
  and it would read beside the verbs Add and Remove.
  """
  attr :origin, :atom, required: true

  def origin_tag(%{origin: origin} = assigns) when origin in [:kit, :added, nil], do: ~H""

  def origin_tag(assigns) do
    ~H"""
    <span
      class={[
        "rounded-chip border px-1 text-xs leading-4 font-medium whitespace-nowrap",
        @origin == :user && "border-line bg-sunk text-ink-muted",
        @origin == :ai && "border-current/20 bg-ai-soft text-ai-soft-ink"
      ]}
      title={origin_title(@origin)}
    >
      {origin_label(@origin)}
    </span>
    """
  end

  defp origin_label(:user), do: gettext("Custom")
  defp origin_label(:ai), do: gettext("AI")

  defp origin_title(:user), do: gettext("A skill you added")
  defp origin_title(:ai), do: gettext("Added by the coach")

  ## Readings, estimates and steps

  @doc """
  A reading: a value the planner measured, set as one figure in the body
  face at 500 with tabular figures, so a column of readings lines up
  (docs/design.md, Type). A duration's unit is quieter than its figure: a
  step smaller, at 400, in the faint ink (`.reading-unit` in `app.css`),
  after a no-break space set at the unit's own size, so "28.7 h" sits close
  and never breaks.

  Give `minutes` for a duration, written as `UformWeb.Format.duration/1`
  writes it ("2 h", "6.4 h", "45 min"), or with `fixed` with one decimal
  on every hour count ("2.0 h"), so a column of readings lines up. Give
  `text` for any other reading: a finish date, "3 of 9"; with `unit` a
  figure that arrives as parts ("−7.2" and "h", `Format.signed_duration_parts/1`)
  gets the same quieter unit. Only durations' units ("h", "min") are set
  apart: "11 days" stays one run of text. `unit_class` restyles the unit;
  a size utility there replaces its size (the landing hero halves it).

  The styled runs would reach a screen reader as two pieces ("28.7", "h"),
  so they are hidden from it and a plain copy ("28.7 h") is read instead;
  the copy can't be selected, so copying the page yields the figure once. A
  container that gives its whole sentence one plain copy passes `sr={false}`
  to the readings inside it. `data-reading` marks every reading for tests.

      <.reading minutes={384} class="text-3xl" />
      <.reading text={Format.date(finish_on, today)} />
  """
  attr :minutes, :integer, default: nil
  attr :text, :string, default: nil
  attr :unit, :string, default: nil, doc: "with `text`: a duration's unit, set apart"
  attr :fixed, :boolean, default: false

  attr :sr, :boolean,
    default: true,
    doc: "read one plain copy; false inside a container's own copy"

  attr :class, :any, default: nil
  attr :unit_class, :any, default: nil, doc: "restyles the unit; a size utility replaces its size"
  attr :rest, :global

  def reading(assigns) do
    {value, unit} = reading_value(assigns)

    assigns =
      assign(assigns,
        value: value,
        # the no-break space sits inside the unit, at the unit's size
        unit_text: unit && "\u00A0" <> unit,
        plain: if(unit, do: value <> " " <> unit, else: value)
      )

    ~H"""
    <span
      data-reading
      class={["font-sans font-medium whitespace-nowrap tabular-nums", @class]}
      {@rest}
      phx-no-format
    ><span :if={@sr} class="sr-only select-none">{@plain}</span><span aria-hidden={@sr && "true"}>{@value}<span :if={@unit_text} class={["reading-unit", @unit_class]}>{@unit_text}</span></span></span>
    """
  end

  defp reading_value(%{minutes: minutes, fixed: fixed}) when is_integer(minutes),
    do: Format.duration_parts(minutes, fixed: fixed)

  defp reading_value(%{text: text, unit: unit}) when is_binary(text), do: {text, unit}

  @doc """
  The signature: the transfer reading.

  The bar is the baseline time (`base_minutes`). The cool fill is the real
  estimate (`minutes`), the instrument's reading; the hatched cool tail is
  the time transfer from a known skill saves (`discount` of the baseline),
  and nothing else: what years of experience take off stays plain track.
  `progress` (minutes already studied, the person's) runs in amber from
  the start of the fill.

  The line under it says the same in readings: the estimate beside
  its struck baseline, the saving ("−35%") in cool and the skill it came
  from in amber ("from React.js"). The bar itself is decorative for screen
  readers. Once study has started the estimate reads "11.4 h left of
  11.8 h", and an `experience_factor` other than 1.0 shows as "−10% for
  experience".

  In a column of rows, `scale_minutes` (the longest `bar_track/3` of the
  list) makes each bar that step's share of the longest, track and hatch
  inside it, so the column reads as where the hours go; without it the bar
  fills its box.
  """
  attr :id, :string, default: nil
  attr :minutes, :integer, required: true
  attr :base_minutes, :integer, required: true
  attr :progress, :integer, default: 0
  attr :discount, :float, default: 0.0
  attr :transfer_from, :string, default: nil, doc: "display name of the source skill"
  attr :experience_factor, :float, default: 1.0, doc: "how years of experience scale the estimate"
  attr :scale_minutes, :integer, default: nil, doc: "the list's longest track, `bar_track/3`"
  attr :show_label, :boolean, default: true
  attr :class, :any, default: nil

  def estimate_bar(assigns) do
    %{minutes: minutes, base_minutes: base} = assigns
    transferred = transfer_minutes(base, assigns.discount)
    track = bar_track(minutes, base, assigns.discount)
    saved = max(base - minutes, 0)
    scale = assigns.scale_minutes

    assigns =
      assign(assigns,
        track_pct: if(is_integer(scale), do: pct(track, max(scale, track)), else: nil),
        est_pct: pct(minutes, track),
        saved_pct: pct(transferred, track),
        progress_pct: pct(min(assigns.progress, assigns.minutes), track),
        saved: saved,
        estimate: estimate_parts(assigns.minutes, assigns.progress),
        transfer: transfer_parts(assigns.discount, assigns.transfer_from),
        experience: experience_parts(assigns.experience_factor)
      )

    ~H"""
    <div id={@id} class={["min-w-0", @class]}>
      <div class="flex h-2 w-full" aria-hidden="true">
        <div
          data-track
          class={[
            "relative flex h-full overflow-hidden rounded-chip bg-line",
            is_nil(@track_pct) && "w-full"
          ]}
          style={@track_pct && "width: #{@track_pct}%"}
        >
          <%!-- progress in the bright amber, then a 2px seam (outside its
               width, so a small fill keeps its size) before the cool --%>
          <span class="relative h-full bg-cool" style={"width: #{@est_pct}%"}>
            <span
              :if={@progress_pct > 0}
              class="absolute inset-y-0 left-0 box-content border-r-2 border-surface bg-sun"
              style={"width: #{@progress_pct / max(@est_pct, 1) * 100}%"}
            />
          </span>
          <span
            :if={@saved_pct > 0}
            class="hatch-saved h-full border-l-2 border-surface"
            style={"width: #{@saved_pct}%"}
          />
        </div>
      </div>
      <p :if={@show_label} class="mt-2 flex flex-wrap items-baseline gap-x-2.5 gap-y-1 text-sm">
        <.phrase parts={@estimate} class="text-ink" />
        <.struck :if={@saved > 0} minutes={@base_minutes} />
        <.phrase :if={@transfer} parts={@transfer} class="text-primary" />
        <.phrase
          :if={@experience}
          parts={@experience}
          class="text-ink-muted"
          title={gettext("Estimates scale with your years as a developer")}
        />
      </p>
    </div>
    """
  end

  @doc """
  What years of experience do to every estimate, as a phrase with its
  figure a reading: "−10% for experience", "+20% while you're new to the
  field". Nothing at a factor of 1.0. A list states it once (the factor is
  the same for every step), rather than on every row.
  """
  attr :factor, :float, required: true
  attr :class, :any, default: nil

  def experience_note(assigns) do
    assigns = assign(assigns, :parts, experience_parts(assigns.factor))

    ~H"""
    <.phrase
      :if={@parts}
      parts={@parts}
      class={@class}
      title={gettext("Estimates scale with your years as a developer")}
    />
    """
  end

  # A run of text whose figures are readings. Each part is {text, face}
  # (`:figure`, `:saving` in cool, or plain `:text`); the spaces live inside
  # the texts, so the run reads as one phrase ("11.4 h left of 11.8 h") to a
  # screen reader and to tests. `figure_class` colours the plain figures.
  attr :parts, :list, required: true
  attr :class, :any, default: nil
  attr :figure_class, :any, default: nil
  attr :rest, :global

  defp phrase(assigns) do
    ~H"""
    <span class={@class} {@rest} phx-no-format><%= for {text, face} <- @parts do %><%= if face == :text do %>{text}<% else %><.reading text={figure_value(text)} unit={figure_unit(text)} class={if face == :saving, do: "text-cool", else: @figure_class} /><% end %><% end %></span>
    """
  end

  # A phrase's figure: its text, or a duration as {figure, unit}.
  defp figure_value({value, _unit}), do: value
  defp figure_value(text), do: text
  defp figure_unit({_value, unit}), do: unit
  defp figure_unit(_text), do: nil

  defp estimate_parts(minutes, progress) when progress > 0 do
    [
      {Format.duration_parts(max(minutes - progress, 0)), :figure},
      {" " <> gettext("left of") <> " ", :text},
      {Format.duration_parts(minutes), :figure}
    ]
  end

  defp estimate_parts(minutes, _progress), do: [{Format.duration_parts(minutes), :figure}]

  @doc """
  The length of a step's estimate bar, in minutes: its baseline, or its
  estimate plus the transfer's saving when experience made it longer. The
  longest across a list is that list's `scale_minutes`.
  """
  @spec bar_track(integer(), integer(), number() | nil) :: pos_integer()
  def bar_track(minutes, base, discount),
    do: max(max(base, minutes + transfer_minutes(base, discount)), 1)

  @doc "The longest `bar_track/3` of `{minutes, base, discount}` rows, or nil for none."
  @spec bar_scale([{integer(), integer(), number() | nil}]) :: pos_integer() | nil
  def bar_scale([]), do: nil
  def bar_scale(rows), do: rows |> Enum.map(fn {m, b, d} -> bar_track(m, b, d) end) |> Enum.max()

  # The part of the baseline a known skill's transfer takes off.
  defp transfer_minutes(base, discount) when is_number(discount) and discount > 0,
    do: round(base * discount)

  defp transfer_minutes(_base, _discount), do: 0

  # "−35% from React.js": the saving in cool, the skill it came from in amber.
  defp transfer_parts(discount, from) do
    case Format.discount(discount) do
      nil ->
        nil

      saving ->
        from_part = if from, do: [{" " <> gettext("from %{skill}", skill: from), :text}], else: []
        [{saving, :saving} | from_part]
    end
  end

  # "−10% for experience", "+20% while you're new to the field", or nil.
  defp experience_parts(factor) when is_number(factor) do
    percent = round(abs(factor - 1.0) * 100)

    cond do
      percent == 0 ->
        nil

      factor < 1.0 ->
        [{"−#{percent}%", :figure}, {" " <> gettext("for experience"), :text}]

      true ->
        [{"+#{percent}%", :figure}, {" " <> gettext("while you're new to the field"), :text}]
    end
  end

  defp experience_parts(_factor), do: nil

  defp pct(_part, 0), do: 0
  defp pct(part, whole), do: Float.round(part / whole * 100, 2)

  @doc """
  One step of a learning path, as a row of the path's record: its place in
  the order, the skill and level change, its hours as a reading beside the
  struck baseline, the transfer and experience that explain them, why the
  step is needed, and actions.

  `state` is `:current` (today's step: the bright-amber marker), `:pending`,
  `:done` (an ok check; it keeps its reading but no bar, note or reasons)
  or `:skipped`. A skipped step takes no study time, so it shows no level
  change, reading or bar: it says why it was skipped instead
  (`skip_reason`, e.g. from `UformWeb.PlanText.skipped_reason_parts/2`, or
  "Not scheduled" without one; a transfer's saving and skill keep their
  colours) and keeps its transfer note.

  A row (`lead` false) is one line of a ledger from `sm`: the name and the
  level change, and in a right-hand column the reading, the struck baseline
  and a small bar; its actions sit under that column. `fold` keeps a long
  list scannable: the note and the reasons wait behind a "Why this step"
  disclosure, and the experience line is left to the list's head (it is
  the same for every step). `lead` sets a screen's one lead step (Today):
  its hours at display size, the bar under the whole row, its actions under
  its text, and on phones the details running under the marker.

  `frame` (default `true`) draws the step as its own card. Pass
  `frame={false}` for a row inside a surface that already frames it (a
  panel, or a list divided by lines); the caller then sets the padding and
  the current row's tint (`bg-sun-soft`). The `inner_block` draws under the
  whole step, the row's full width, below its actions (coach notes); it brings
  its own spacing, so an empty one leaves no gap. `extras` toggles sit beside
  "Why this step".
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

  attr :skip_reason, :any,
    default: nil,
    doc: "why a skipped step is skipped: `PlanText.skipped_reason_parts/2`, or a sentence"

  attr :lead, :boolean, default: false, doc: "the screen's one lead step, at display size"
  attr :fold, :boolean, default: false, doc: "the note and reasons behind a disclosure"
  attr :frame, :boolean, default: true, doc: "draw the step as its own card"
  attr :scale_minutes, :integer, default: nil, doc: "a row's bar scale: the list's longest"
  attr :class, :any, default: nil
  slot :actions
  slot :extras, doc: "disclosure toggles that sit beside \"Why this step\""
  slot :inner_block

  def step_card(assigns) do
    %{minutes: minutes, progress: progress, base_minutes: base, state: state} = assigns
    transfer = transfer_parts(assigns.discount, assigns.transfer_from)
    settled = state in [:done, :skipped]
    folded = assigns.fold and not assigns.lead
    note = state != :done && assigns.transfer_note
    reasons = if settled, do: [], else: assigns.reasons

    assigns =
      assign(assigns,
        left: if(progress > 0, do: max(minutes - progress, 0), else: minutes),
        saved: max(base - minutes, 0),
        transfer: transfer,
        experience: !folded && experience_parts(assigns.experience_factor),
        settled: settled,
        note: note,
        reasons: reasons,
        why: folded and (is_binary(note) or reasons != []),
        folded: folded
      )

    ~H"""
    <article
      id={@id}
      class={[
        @frame && "rounded-card border bg-surface p-4 sm:p-5",
        @frame && if(@state == :current, do: "border-primary", else: "border-line"),
        @class
      ]}
      aria-current={@state == :current && "step"}
    >
      <%!-- a row's hours column has one width down the list, so every
           row's reading, bar and actions start on the same edge --%>
      <div class={[
        "grid grid-cols-[1.75rem_minmax(0,1fr)] gap-x-3 sm:gap-x-6",
        if(@lead,
          do: "sm:grid-cols-[1.75rem_minmax(0,1fr)_auto]",
          else: "sm:grid-cols-[1.75rem_minmax(0,1fr)_var(--hours-col)]"
        )
      ]}>
        <span class={[
          "mt-0.5 flex size-7 items-center justify-center rounded-chip text-sm font-medium tabular-nums",
          @state == :current && "bg-sun text-sun-ink",
          @state == :pending && "border border-line-strong text-ink-muted",
          @state == :done && "bg-ok-soft text-ok-soft-ink",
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

        <div class="min-w-0">
          <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
            <h3 class={[
              if(@lead, do: "text-xl", else: "text-lg"),
              if(@settled, do: "text-ink-muted", else: "text-ink")
            ]}>
              {@name}
            </h3>
            <.origin_tag origin={@origin} />
            <.tag :if={@importance == :recommended} tone="neutral">{gettext("Optional")}</.tag>
            <.level_change
              :if={!@lead and @state != :skipped}
              from={@from}
              to={@to}
              class="basis-full sm:ml-1 sm:basis-auto"
            />
          </div>
          <p :if={@state == :skipped} class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
            <.why_skipped reason={@skip_reason} />
          </p>
          <.level_change :if={@lead} from={@from} to={@to} class="mt-1" />
        </div>

        <%!-- The reading: what's left (or the estimate), what it's left of,
             and the struck baseline. Read aloud: "11.4 h left of 11.8 h
             instead of 14 h". --%>
        <div
          :if={@state != :skipped}
          class={[
            "mt-2 min-w-0 sm:col-start-3 sm:row-start-1 sm:mt-0",
            if(@lead, do: "col-span-2 sm:col-end-4 sm:text-right", else: "col-start-2")
          ]}
        >
          <%= if @lead do %>
            <p class="flex flex-col items-start sm:items-end">
              <.reading minutes={@left} class="text-3xl tracking-display text-ink" />
              <span
                :if={@progress > 0 or @saved > 0}
                class="flex flex-wrap items-baseline gap-x-2 text-sm text-ink-muted sm:justify-end"
              >
                <span :if={@progress > 0}>
                  {gettext("left of")} <.reading minutes={@minutes} class="text-ink" />
                </span>
                <.struck :if={@saved > 0} minutes={@base_minutes} />
              </span>
            </p>
          <% else %>
            <%!-- the reading on the column's edge, its struck baseline after
                 it; a started step says what it's left of on a second line;
                 the bar starts on the same edge, at zero --%>
            <p class="flex flex-wrap items-baseline gap-x-2">
              <.reading
                minutes={@left}
                class={["text-base", if(@state == :done, do: "text-ink-muted", else: "text-ink")]}
              />
              <.struck :if={@progress == 0 and @saved > 0} minutes={@base_minutes} />
            </p>
            <p
              :if={@progress > 0}
              class="flex flex-wrap items-baseline gap-x-2 text-sm text-ink-muted"
            >
              <span>{gettext("left of")} <.reading minutes={@minutes} class="text-ink" /></span>
              <.struck :if={@saved > 0} minutes={@base_minutes} />
            </p>
            <.estimate_bar
              :if={@state != :done}
              minutes={@minutes}
              base_minutes={@base_minutes}
              progress={@progress}
              discount={@discount}
              scale_minutes={@scale_minutes}
              show_label={false}
              class="mt-2 w-full"
            />
          <% end %>
        </div>

        <%!-- a row's actions: right under its bar, on phones and from sm in
             the hours column (a skipped row has no hours, so they take its
             place), so they never drop with a transfer line or reasons beside
             them; before the disclosures, so Tab follows the eye --%>
        <div
          :if={!@lead and @actions != []}
          class={[
            "col-start-2 mt-2 flex flex-wrap items-center gap-2 sm:col-start-3 sm:self-start",
            if(@state == :skipped,
              do: "sm:row-start-1 sm:mt-0",
              else: "sm:row-span-2 sm:row-start-2"
            )
          ]}
        >
          {render_slot(@actions)}
        </div>

        <div class={[
          "min-w-0",
          if(@lead, do: "col-span-2 sm:col-start-2 sm:col-end-4", else: "col-start-2")
        ]}>
          <.estimate_bar
            :if={@lead and @state != :skipped}
            minutes={@minutes}
            base_minutes={@base_minutes}
            progress={@progress}
            discount={@discount}
            show_label={false}
            class="mt-4"
          />
          <p
            :if={@state != :skipped and (@transfer || @experience)}
            class="mt-2 flex flex-wrap items-baseline gap-x-3 gap-y-1 text-sm"
          >
            <.phrase :if={@transfer} parts={@transfer} class="text-primary" />
            <.phrase
              :if={@experience}
              parts={@experience}
              class="text-ink-muted"
              title={gettext("Estimates scale with your years as a developer")}
            />
          </p>
          <.step_why :if={!@folded} note={@note} reasons={@reasons} />
          <div
            :if={@lead and @actions != []}
            class="mt-5 flex flex-wrap items-center gap-2"
          >
            {render_slot(@actions)}
          </div>
        </div>

        <%!-- a row's disclosures, in the text column under its transfer line --%>
        <div
          :if={!@lead and (@why or @extras != [])}
          class="col-start-2 mt-2 flex flex-wrap items-center gap-x-4 gap-y-1"
        >
          <button
            :if={@why}
            id={"#{@id}-why-toggle"}
            type="button"
            aria-expanded="false"
            aria-controls={"#{@id}-why"}
            phx-click={toggle_why(@id)}
            class={[
              "group -ml-1 inline-flex min-h-8 items-center gap-1 rounded-control px-1 text-sm max-sm:min-h-11",
              "text-ink-muted transition-[color] duration-(--motion-fast) hover:text-ink"
            ]}
          >
            {gettext("Why this step")}<span class="sr-only">: {@name}</span>
            <.icon
              name="hero-chevron-right-mini"
              class="size-4 transition-transform duration-(--motion-fast) ease-out-soft group-aria-expanded:rotate-90"
            />
          </button>
          {render_slot(@extras)}
        </div>
        <div :if={@why} id={"#{@id}-why"} class="col-start-2 hidden pb-1">
          <.step_why note={@note} reasons={@reasons} />
        </div>
        <%!-- anything a screen adds under the whole step (coach notes) --%>
        <div :if={@inner_block != []} class="col-span-full min-w-0">
          {render_slot(@inner_block)}
        </div>
      </div>
    </article>
    """
  end

  @doc """
  The baseline a reading replaces, struck through in the faint ink, as a
  reading. Read aloud: "instead of 14 h". A ledger row puts it beside its
  reading, in the hours column. `fixed` keeps one decimal on every hour
  count, as its reading does; `class` is the size and replaces `text-sm`.
  """
  attr :minutes, :integer, required: true
  attr :fixed, :boolean, default: false
  attr :class, :any, default: "text-sm", doc: "the size utility; replaces text-sm"

  def struck(assigns) do
    ~H"""
    <span class={["text-ink-faint", @class]}>
      <span class="sr-only">{gettext("instead of")}</span>
      <.reading minutes={@minutes} fixed={@fixed} class="reading-struck" data-struck />
    </span>
    """
  end

  # What carries over (the transfer note) and why the step is in the plan.
  attr :note, :any, required: true
  attr :reasons, :list, required: true

  defp step_why(assigns) do
    ~H"""
    <p :if={@note} class="mt-2 max-w-prose text-sm text-ink-muted text-pretty">{@note}</p>
    <ul :if={@reasons != []} class="mt-2 max-w-prose space-y-0.5 text-sm text-ink-muted">
      <li :for={reason <- @reasons} class="flex items-start gap-1.5">
        <.icon name="hero-link-mini" class="mt-0.5 size-3.5 shrink-0 text-ink-faint" />
        <span>{reason}</span>
      </li>
    </ul>
    """
  end

  defp toggle_why(id) do
    JS.toggle(to: "##{id}-why")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "##{id}-why-toggle")
  end

  @doc """
  A transfer as a phrase: the saving in cool and the skill it came from in
  amber ("−13% from Docker"), its figure a reading. Nothing without a
  saving. `estimate_bar/1` and `step_card/1` say it the same way.
  """
  attr :discount, :float, default: 0.0
  attr :from, :string, default: nil, doc: "display name of the source skill"
  attr :class, :any, default: nil

  def transfer_phrase(assigns) do
    assigns = assign(assigns, :parts, transfer_parts(assigns.discount, assigns.from))

    ~H"""
    <.phrase :if={@parts} parts={@parts} class={["text-primary", @class]} />
    """
  end

  @doc """
  Why a step is skipped, from `UformWeb.PlanText.skipped_reason_parts/2`:
  a transfer (`{:transfer, discount, skill, rest}`, "−50% from React.js
  leaves under 30 min.") keeps the saving in cool and the skill in amber;
  any other reason (`{:text, sentence}`, or a plain sentence) is plain
  text, and none reads "Not scheduled".
  """
  attr :reason, :any,
    default: nil,
    doc: "`{:transfer, discount, from, rest}`, `{:text, sentence}`, a sentence or nil"

  def why_skipped(assigns) do
    ~H"""
    <%= case @reason do %>
      <% {:transfer, discount, from, rest} -> %>
        <.phrase parts={transfer_parts(discount, from)} class="text-primary" />{rest}
      <% {:text, text} -> %>
        {text}
      <% text -> %>
        {text || gettext("Not scheduled")}
    <% end %>
    """
  end

  ## Budget and progress

  @doc """
  A linear progress bar with an accessible value: steps done, in ok. The
  fill scales from the left (a transform), so a change animates without
  animating a width.
  """
  attr :id, :string, default: nil
  attr :value, :integer, required: true
  attr :max, :integer, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil

  def progress_bar(assigns) do
    assigns =
      assign(assigns, :scale, min(assigns.value, assigns.max) / max(assigns.max, 1))

    ~H"""
    <div
      id={@id}
      role="progressbar"
      aria-label={@label}
      aria-valuemin="0"
      aria-valuemax={@max}
      aria-valuenow={@value}
      class={["h-2 w-full overflow-hidden rounded-chip bg-line", @class]}
    >
      <div
        class="h-full w-full origin-left bg-ok transition-transform duration-(--motion-slow) ease-out-soft"
        style={"transform: scaleX(#{Float.round(@scale, 4)})"}
      />
    </div>
    """
  end

  @doc """
  Shows whether the path fits the time budget: a line from `today` to the
  `deadline`, the planned time in cool and the finish date marked on it.
  Past the deadline the overflow turns to the bright amber (sun, a deviation
  that reads against the cool by its lightness, never a dark brown) and
  says by how much; the deadline is then labelled under its tick and the
  bar's right end with the finish date. Without a deadline it shows the
  finish date alone.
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
          <.reading minutes={@remaining_minutes} class="text-lg text-ink" />
          {gettext("to go, finishing")}
          <.reading text={Format.date(@finish_on, @today)} class="text-ink" />
        </p>
        <%= cond do %>
          <% is_nil(@deadline) -> %>
            <.tag tone="neutral">{gettext("no deadline")}</.tag>
          <% @over_days > 0 -> %>
            <.tag tone="warn" icon="hero-exclamation-triangle-mini">
              {gettext("over by %{days}", days: Format.days(@over_days))}
            </.tag>
          <% true -> %>
            <.tag tone="ok" icon="hero-check-mini">
              {gettext("fits, %{days} to spare", days: Format.days(@spare_days))}
            </.tag>
        <% end %>
      </div>
      <div :if={@deadline} class="relative mt-3" aria-hidden="true">
        <div class="flex h-2 w-full overflow-hidden rounded-chip bg-line">
          <span class="h-full bg-cool" style={"width: #{@fill_pct}%"} />
          <span
            :if={@over_days > 0}
            class="h-full border-l-2 border-surface bg-sun"
            style={"width: #{@over_pct}%"}
          />
        </div>
        <span
          class="absolute -top-1 h-4 w-0.5 bg-ink"
          style={"left: calc(#{@deadline_pct}% - 1px)"}
        />
      </div>
      <%= cond do %>
        <% is_nil(@deadline) -> %>
        <% @over_days > 0 -> %>
          <%!-- Over: the deadline is labelled under its tick (anchored at the
               same share of its own width, so it never runs off either end),
               and the bar's right end is the finish date. --%>
          <div class="relative mt-1.5 h-4 text-xs text-ink-faint">
            <span
              id={@id && "#{@id}-deadline"}
              class="absolute top-0 whitespace-nowrap"
              style={"left: #{@deadline_pct}%; transform: translateX(-#{@deadline_pct}%)"}
            >
              {gettext("Deadline")} <.reading text={Format.date(@deadline, @today)} />
            </span>
          </div>
          <div class="mt-1 flex justify-between gap-4 text-xs text-ink-faint">
            <span>{gettext("Today")}</span>
            <span id={@id && "#{@id}-finish"}>
              {gettext("Finish")} <.reading text={Format.date(@finish_on, @today)} />
            </span>
          </div>
        <% true -> %>
          <%!-- Fits: the deadline is the bar's right end. --%>
          <div class="mt-1.5 flex justify-between gap-4 text-xs text-ink-faint">
            <span>{gettext("Today")}</span>
            <span id={@id && "#{@id}-deadline"}>
              {gettext("Deadline")} <.reading text={Format.date(@deadline, @today)} />
            </span>
          </div>
      <% end %>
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
  A `:cached` or `:fallback` badge shows the `reason` in brackets, and every
  badge carries `data-status`. It is a status read whole (`aria-atomic`), so
  asking again over an answer (`asking`) keeps the badge as it is on screen
  and reads "Asking again", then the outcome, even when that is the same
  fallback.
  """
  attr :id, :string, default: nil
  attr :status, :atom, required: true, values: [:ai, :cached, :fallback, :loading]
  attr :reason, :string, default: nil
  attr :label, :string, default: nil

  attr :asking, :boolean,
    default: false,
    doc:
      "asking again over this answer: it looks the same, so Ask again beside it never moves, " <>
        "and reads \"Asking again\" until the answer settles, then the outcome"

  def ai_badge(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "inline-flex items-center gap-1 rounded-chip border px-1.5 py-0.5 text-xs font-medium",
        @status == :ai && "border-current/20 bg-ai-soft text-ai-soft-ink",
        @status == :cached && is_nil(@reason) && "border-line bg-sunk text-ink-muted",
        @status == :cached && @reason && "border-current/20 bg-warn-soft text-warn-soft-ink",
        @status == :fallback && "border-current/20 bg-warn-soft text-warn-soft-ink",
        @status == :loading && "border-line bg-sunk text-ink-muted"
      ]}
      title={@reason}
      role="status"
      aria-atomic="true"
      data-status={@status}
    >
      <span :if={@asking} class="sr-only">{gettext("Asking again")}</span>
      <%= case @status do %>
        <% :ai -> %>
          <.icon name="hero-sparkles-mini" class="size-3.5" />
          <span aria-hidden={@asking && "true"}>{@label || gettext("AI")}</span>
        <% :cached -> %>
          <.icon name="hero-archive-box-mini" class="size-3.5" />
          <span aria-hidden={@asking && "true"}>
            {@label || gettext("Saved answer")}<span :if={@reason} class="font-normal"> ({@reason})</span>
          </span>
        <% :fallback -> %>
          <.icon name="hero-information-circle-mini" class="size-3.5" />
          <span aria-hidden={@asking && "true"}>
            {@label || gettext("Standard notes")}<span :if={@reason} class="font-normal"> ({@reason})</span>
          </span>
        <% :loading -> %>
          <.icon name="hero-arrow-path-mini" class="size-3.5 motion-safe:animate-spin" />
          <span>{@label || gettext("Thinking")}</span>
      <% end %>
    </span>
    """
  end

  @doc """
  A disclosure toggle: a quiet text button with a chevron that turns when
  `expanded` (`aria-expanded`). "Why this step" on a path row, "Coach notes"
  and "More from the coach" use it. The caller sets `phx-click`, `aria-controls`
  and the label; the chevron follows `aria-expanded`, also when a `JS`
  command toggles it.
  """
  attr :id, :string, required: true
  attr :expanded, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def disclosure(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      aria-expanded={to_string(@expanded)}
      class={[
        "group -ml-1 inline-flex min-h-8 items-center gap-1 rounded-control px-1 text-sm max-sm:min-h-11",
        "text-ink-muted transition-[color] duration-(--motion-fast) hover:text-ink",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
      <.icon
        name="hero-chevron-right-mini"
        class="size-4 transition-transform duration-(--motion-fast) ease-out-soft group-aria-expanded:rotate-90"
      />
    </button>
    """
  end

  @doc """
  "Ask again" for a coach answer: a small ghost button that sends `event`,
  with any `phx-value-*` and `aria-label` passed through. While `busy?` it
  keeps its colour with a turning arrow and `aria-busy`, so focus stays on it
  (`data-busy-server`: the server, not a click, says when it's done). Callers
  hold a retry busy for a moment (`UformWeb.CoachCalls.hold/2`), so one that
  fails at once still visibly turns.

  `tone={:ai}` (the default) sets it in the AI tint's ink with a tinted
  hover, which is what makes it read as a button on the coach's tint and on
  the plain sheet beside a coach badge; `:plain` is the quiet ghost, for a
  standard summary. `class` places it; on phones, where it wraps under its
  badge, pull it back by its padding (`max-sm:-ml-4`) and widen the row's gap
  as much (`max-sm:gap-x-7`), so its label starts on the badge's edge.
  """
  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :busy?, :boolean, default: false
  attr :tone, :atom, values: [:ai, :plain], default: :ai
  attr :class, :any, default: nil
  attr :rest, :global

  def ask_again(assigns) do
    ~H"""
    <.button
      id={@id}
      variant="ghost"
      size="sm"
      phx-click={@event}
      aria-busy={to_string(@busy?)}
      data-busy-server
      class={[
        "sm:-mr-3",
        @tone == :ai &&
          "text-ai-soft-ink! not-disabled:hover:bg-ai-soft-ink/10! not-disabled:hover:text-ai-soft-ink!",
        @busy? && "cursor-progress",
        @class
      ]}
      {@rest}
    >
      <.icon
        :if={@busy?}
        name="hero-arrow-path-mini"
        class="size-4 shrink-0 motion-safe:animate-spin"
      />
      {gettext("Ask again")}
    </.button>
    """
  end

  @doc """
  The coach's transfer notes for one step, on the AI tint, in a compact form:
  a status badge and "Ask again", the suggestion (`UformWeb.CoachText.adjust/3`,
  led by the step's hours), the micro-task and the first thing that carries
  over. The rest (more carry-overs, what works differently, what to watch out
  for, the links) waits behind "More from the coach".

  `result` is a `Uform.Coach.Result` holding `Uform.Coach.TransferNotes`,
  `:loading` (the badge over a skeleton the size of the compact answer), or
  `{:loading, result}`, asking again: the earlier notes and their badge stay
  as they were (the badge reads "Asking again"), so nothing moves, and
  "Ask again" keeps its colour with a turning arrow, so focus stays on it. `minutes` is the step's estimate, for the suggestion's hours,
  and `skip_label` the label of the screen's skip control. `names` maps skill
  keys to names. All text is the model's, so it is escaped, and a link shows
  only if `Uform.Coach.DocLinks.allowed?/1` says so, even when the notes were
  stored. "Ask again" sends `refresh_notes` with the step's id. `class` is the
  zone's spacing: the caller decides how it sits.
  """
  attr :id, :string, required: true
  attr :result, :any, required: true, doc: "a `Result`, `:loading` or `{:loading, Result}`"
  attr :step_id, :string, required: true
  attr :step_name, :string, default: nil
  attr :minutes, :integer, default: nil, doc: "the step's estimate"
  attr :skip_label, :string, default: "Skip, I know it"
  attr :names, :map, default: %{}
  attr :class, :any, default: nil

  def coach_notes(assigns) do
    assigns = assign(assigns, notes_view(assigns.result, assigns))

    ~H"""
    <section
      id={@id}
      aria-label={gettext("Coach notes")}
      aria-busy={to_string(@busy?)}
      data-step-id={@step_id}
      class={["bg-ai-soft text-ai-soft-ink", @class]}
    >
      <%!-- as tall as the row with "Ask again", so hiding it while loading
           moves nothing. On phones "Ask again" pulls back by its padding
           (-ml-4) and the gap grows by as much (gap-x-7), so it wraps at the
           same width as before, and once wrapped its label starts on the
           badge's edge. --%>
      <div class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1 max-sm:min-h-11 max-sm:gap-x-7">
        <.ai_badge id={"#{@id}-badge"} status={@status} reason={@reason} asking={@asking?} />
        <.ask_again
          :if={@result != :loading}
          id={"#{@id}-refresh"}
          event="refresh_notes"
          phx-value-id={@step_id}
          busy?={@busy?}
          aria-label={@step_name && gettext("Ask again: %{name}", name: @step_name)}
          class="max-sm:-ml-4"
        />
      </div>
      <%!-- the compact answer's shape: the suggestion, then two short blocks --%>
      <div :if={@busy? and @notes == nil} class="mt-3 max-w-[54ch] space-y-4" aria-hidden="true">
        <div class="space-y-2">
          <div class="skeleton skeleton-on-tint h-4 w-full" />
          <div class="skeleton skeleton-on-tint h-4 w-4/5" />
          <div class="skeleton skeleton-on-tint h-4 w-2/5 sm:hidden" />
        </div>
        <div :for={_ <- 1..2} class="space-y-2">
          <div class="skeleton skeleton-on-tint h-4 w-24" />
          <div class="skeleton skeleton-on-tint h-4 w-full" />
          <div class="skeleton skeleton-on-tint h-4 w-3/5" />
          <%!-- real blocks wrap to more lines on a phone --%>
          <div class="skeleton skeleton-on-tint h-4 w-2/5 sm:hidden" />
        </div>
        <%!-- the "More from the coach" toggle's row --%>
        <div class="flex min-h-8 items-center max-sm:min-h-11">
          <div class="skeleton skeleton-on-tint h-4 w-36" />
        </div>
      </div>
      <div :if={@notes} class="mt-3 max-w-[54ch] space-y-3 text-sm">
        <p :if={@adjust} id={"#{@id}-adjust"} class="text-pretty">
          <.coach_text text={@adjust} />
        </p>
        <div :if={@notes.micro_task} id={"#{@id}-task"}>
          <h4 class="font-medium">{gettext("Try this")}</h4>
          <p class="mt-1 text-pretty"><.coach_text text={CoachText.sentence(@notes.micro_task)} /></p>
        </div>
        <div :if={@first} id={"#{@id}-carries"}>
          <h4 class="font-medium">{gettext("Carries over")}</h4>
          <p class="mt-1 text-pretty">
            {gettext("from")} {from_name(@first.from, @names)}: <.coach_text text={@first.note} />
          </p>
        </div>
        <div :if={@more?}>
          <.disclosure
            id={"#{@id}-more-toggle"}
            class="text-ai-soft-ink! hover:text-ai-soft-ink!"
            aria-controls={"#{@id}-more"}
            phx-click={toggle_more(@id)}
          >
            {gettext("More from the coach")}
          </.disclosure>
          <div id={"#{@id}-more"} class="mt-3 hidden space-y-3">
            <div :if={@more != []} id={"#{@id}-carries-more"}>
              <h4 class="font-medium">{gettext("Also carries over")}</h4>
              <ul class="mt-1 space-y-1">
                <li :for={item <- @more}>
                  {gettext("from")} {from_name(item.from, @names)}: <.coach_text text={item.note} />
                </li>
              </ul>
            </div>
            <.notes_list
              :if={@notes.differs != []}
              id={"#{@id}-differs"}
              title={gettext("Works differently")}
              items={@notes.differs}
            />
            <.notes_list
              :if={@notes.pitfalls != []}
              id={"#{@id}-pitfalls"}
              title={gettext("Watch out for")}
              items={@notes.pitfalls}
            />
            <ul :if={@links != []} id={"#{@id}-links"} class="flex flex-wrap gap-x-4 gap-y-1">
              <li :for={link <- @links}>
                <a
                  href={String.trim(link.url)}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="inline-flex items-center gap-1 font-medium underline decoration-current/40 underline-offset-2 transition-[text-decoration-color] duration-(--motion-fast) hover:decoration-current max-sm:min-h-11"
                >
                  {link.title}
                  <.icon name="hero-arrow-top-right-on-square-mini" class="size-4 shrink-0" />
                  <span class="sr-only">({gettext("opens in a new tab")})</span>
                </a>
              </li>
            </ul>
          </div>
        </div>
      </div>
    </section>
    """
  end

  # What the notes show for a result: its badge, the notes (kept while asking
  # again), the suggestion, the first carry-over, the rest and the links.
  defp notes_view(result, assigns) do
    {status, reason, notes, busy?} = notes_state(result)

    base = [
      status: status,
      reason: reason && CoachText.reason(reason),
      notes: notes,
      busy?: busy?,
      asking?: busy? and notes != nil,
      adjust: notes && CoachText.adjust(notes.adjust, assigns.minutes, assigns.skip_label),
      first: nil,
      more: [],
      links: [],
      more?: false
    ]

    if notes, do: Keyword.merge(base, notes_parts(notes)), else: base
  end

  defp notes_state(:loading), do: {:loading, nil, nil, true}
  # asking again: the badge keeps the answer shown, so the row never moves
  defp notes_state({:loading, %Result{status: status, reason: reason, value: notes}}),
    do: {status, reason, notes, true}

  defp notes_state(%Result{status: status, reason: reason, value: notes}),
    do: {status, reason, notes, false}

  defp notes_parts(notes) do
    links = Enum.filter(notes.doc_links, &DocLinks.allowed?(&1.url))
    more? = notes.differs != [] or notes.pitfalls != [] or links != []

    [
      first: List.first(notes.carries_over),
      more: Enum.drop(notes.carries_over, 1),
      links: links,
      more?: more? or length(notes.carries_over) > 1
    ]
  end

  @doc """
  The model's text with its Markdown code spans (`like this`) set in `<code>`.
  The text is escaped like any other (HEEx interpolation, never `raw/1`), so
  HTML inside a span stays text. Backticks that don't pair up stay as written.
  """
  attr :text, :string, required: true

  def coach_text(assigns) do
    assigns = assign(assigns, :segments, code_segments(assigns.text))

    ~H"""
    <span :for={{code?, part} <- @segments} class="contents" phx-no-format><code :if={code?} class="rounded-control bg-ai-soft-ink/10 px-1 py-0.5 font-mono text-[0.9em] break-words">{part}</code><span :if={!code?} class="contents">{part}</span></span>
    """
  end

  # {code?, text} pieces. An odd number of pieces means every backtick has a
  # partner; otherwise (or with an empty span) the text is one plain piece.
  defp code_segments(text) do
    parts = String.split(text, "`")

    pairs =
      parts
      |> Enum.with_index()
      |> Enum.map(fn {part, i} ->
        code? = rem(i, 2) == 1
        {code?, if(code?, do: part, else: CoachText.glue_units(part))}
      end)

    if rem(length(parts), 2) == 1 and
         not Enum.any?(pairs, fn {code?, part} -> code? and part == "" end),
       do: pairs,
       else: [{false, CoachText.glue_units(text)}]
  end

  defp toggle_more(id) do
    JS.toggle(to: "##{id}-more")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "##{id}-more-toggle")
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :items, :list, required: true

  defp notes_list(assigns) do
    ~H"""
    <div id={@id}>
      <h4 class="font-medium">{@title}</h4>
      <ul class="mt-1 list-disc space-y-1 pl-5">
        <li :for={item <- @items}><.coach_text text={item} /></li>
      </ul>
    </div>
    """
  end

  defp from_name("experience", _names), do: gettext("your experience")
  defp from_name(key, names), do: Map.get(names, key, key)

  ## Session cards

  @doc """
  One session's card: where the session sits in its topic ("Topic 3 of 12 ·
  Pattern matching", "Session 2 of 7 · practise"), the idea, a hands-on task
  with a docs link when `Uform.Coach.DocLinks.allowed?/1` passes it, and a
  quick check that answers at once.

  `slot` is `Uform.Planning.Syllabus.locate/2`'s slot, `topic_title` and
  `topic_count` name the topic and count the step's topics, and `card` is a
  `Uform.Coach.TopicCards` card. `result` is the `Uform.Coach.Result` the card
  came from, for the badge: a fallback reads "Standard session" with its
  reason, a stored card "Saved card" (never "answer", beside a quiz). `tally`
  is the topic's answers so far ("1 of 2 right"), shown once there is one.

  Each choice is a `<button>` (`<id>-choice-<index>`) that sends `pick_choice`
  with the step, topic, card and index as `phx-value-*`. Once `picked` holds
  an index the check is a record, not a control: every button is `disabled`
  (so a second pick can't be sent) and keeps its words legible, the pick is
  marked `data-state="right"` or `"wrong"`, the right answer `"missed"` when
  the pick wasn't it, and each says so to screen readers. `<id>-result` is a
  status region from the first render, so "Right." or "Not quite." and the
  reason are announced when they fill it. The marks and the line arrive as
  transitions, so they move when a pick lands, never when a page opens on an
  answered card, and reduced motion zeroes them. A card without a check (the
  standard session) asks the learner to write one thing down instead.

  `state={:loading}` (or no `card` yet) draws a skeleton in the card's shape
  under a loading badge that names what it waits on (`loading_label`), and
  keeps the topic's lines when `slot` is known. All text is the model's, so it
  is escaped and code spans are set by `coach_text/1`. `class` is the zone's
  spacing. `variant` picks one of three looks for review in the style guide:
  `"a"` compact on the coach's tint, `"b"` the idea and task side by side with
  the check as chips, `"c"` a numbered ribbon of the topic's sessions with
  stacked full-width choices.
  """
  attr :id, :string, required: true
  attr :step_id, :string, required: true
  attr :state, :atom, default: :ready, values: [:loading, :ready]
  attr :result, :any, default: nil, doc: "the `Result` the card came from, for its badge"
  attr :slot, :map, default: nil, doc: "`Syllabus.locate/2`'s slot"
  attr :topic_title, :string, default: nil
  attr :topic_count, :integer, default: nil
  attr :card, :any, default: nil, doc: "a `TopicCards` card"
  attr :picked, :integer, default: nil, doc: "the learner's pick: an index into the choices"
  attr :tally, :map, default: %{right: 0, answered: 0}, doc: "the topic's answers so far"
  attr :loading_label, :string, default: "Writing this session"
  attr :variant, :string, default: "a", values: ~w(a b c)
  attr :class, :any, default: nil

  def session_card(assigns) do
    assigns = assign(assigns, session_view(assigns))

    case assigns.variant do
      "b" -> session_card_b(assigns)
      "c" -> session_card_c(assigns)
      _ -> session_card_a(assigns)
    end
  end

  # "a": a compact block on the coach's tint, like the coach notes beside it;
  # the choices sit in two columns from sm.
  defp session_card_a(assigns) do
    ~H"""
    <section
      id={@id}
      data-step-id={@step_id}
      data-variant="a"
      aria-labelledby={@topic_line && "#{@id}-topic"}
      aria-label={!@topic_line && gettext("This session")}
      aria-busy={to_string(@loading?)}
      class={["bg-ai-soft text-ai-soft-ink", @class]}
    >
      <div class="flex min-h-8 items-center max-sm:min-h-11">
        <.session_badge id={"#{@id}-badge"} badge={@badge} />
      </div>
      <.session_lines
        id={@id}
        topic_line={@topic_line}
        session_line={@session_line}
        tint
        class="mt-2"
        title_class="text-base font-medium"
        session_class="text-sm"
      />
      <%= if @loading? do %>
        <.session_skeleton id={"#{@id}-skeleton"} variant="a" />
      <% else %>
        <div class="mt-3 max-w-[60ch] space-y-3 text-sm">
          <div id={"#{@id}-idea"}>
            <h4 class="font-medium">{gettext("The idea")}</h4>
            <p class="mt-1 text-pretty"><.coach_text text={CoachText.sentence(@card.idea)} /></p>
          </div>
          <div id={"#{@id}-task"}>
            <h4 class="font-medium">{gettext("Your task")}</h4>
            <p class="mt-1 text-pretty"><.coach_text text={CoachText.sentence(@card.task)} /></p>
            <.session_doc :if={@doc} id={"#{@id}-doc"} doc={@doc} tint />
          </div>
        </div>
        <div :if={@check} id={"#{@id}-check"} class="mt-4 text-sm">
          <.check_head id={@id} tally={@tally} />
          <p id={"#{@id}-question"} class="mt-1 max-w-[60ch] text-pretty">
            <.coach_text text={@check.question} />
          </p>
          <div
            role="group"
            aria-labelledby={"#{@id}-question"}
            class="mt-2.5 grid gap-2 sm:grid-cols-2"
          >
            <.session_choice
              :for={choice <- @choices}
              id={"#{@id}-choice-#{choice.n}"}
              choice={choice}
              step_id={@step_id}
              slot={@slot}
              variant="a"
            />
          </div>
          <.check_result id={"#{@id}-result"} check={@check} picked={@picked} right?={@right?} tint />
        </div>
        <.session_reflect :if={!@check} id={"#{@id}-reflect"} class="mt-4" />
      <% end %>
    </section>
    """
  end

  # "b": on the surface, the idea and the task side by side between
  # hairlines (stacked on phones), the check under them as a row of chips.
  defp session_card_b(assigns) do
    ~H"""
    <section
      id={@id}
      data-step-id={@step_id}
      data-variant="b"
      aria-labelledby={@topic_line && "#{@id}-topic"}
      aria-label={!@topic_line && gettext("This session")}
      aria-busy={to_string(@loading?)}
      class={["bg-surface text-ink", @class]}
    >
      <div class="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
        <.session_lines
          id={@id}
          topic_line={@topic_line}
          session_line={@session_line}
          class="min-w-0"
          title_class="text-base font-medium text-ink"
          session_class="mt-0.5 text-sm text-ink-muted"
        />
        <.session_badge id={"#{@id}-badge"} badge={@badge} class="sm:mt-0.5" />
      </div>
      <%= if @loading? do %>
        <.session_skeleton id={"#{@id}-skeleton"} variant="b" />
      <% else %>
        <div class="mt-4 grid border-y border-line text-sm sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
          <div id={"#{@id}-idea"} class="py-3 sm:pr-5">
            <h4 class="font-medium text-ink">{gettext("The idea")}</h4>
            <p class="mt-1 text-ink-muted text-pretty">
              <.coach_text text={CoachText.sentence(@card.idea)} />
            </p>
          </div>
          <div id={"#{@id}-task"} class="border-t border-line py-3 sm:border-t-0 sm:border-l sm:pl-5">
            <h4 class="font-medium text-ink">{gettext("Your task")}</h4>
            <p class="mt-1 text-pretty"><.coach_text text={CoachText.sentence(@card.task)} /></p>
            <.session_doc :if={@doc} id={"#{@id}-doc"} doc={@doc} />
          </div>
        </div>
        <div :if={@check} id={"#{@id}-check"} class="mt-4 text-sm">
          <.check_head id={@id} tally={@tally} tally_class="text-ink-muted" />
          <p id={"#{@id}-question"} class="mt-1 max-w-[60ch] text-pretty">
            <.coach_text text={@check.question} />
          </p>
          <div role="group" aria-labelledby={"#{@id}-question"} class="mt-2.5 flex flex-wrap gap-2">
            <.session_choice
              :for={choice <- @choices}
              id={"#{@id}-choice-#{choice.n}"}
              choice={choice}
              step_id={@step_id}
              slot={@slot}
              variant="b"
            />
          </div>
          <.check_result id={"#{@id}-result"} check={@check} picked={@picked} right?={@right?} />
        </div>
        <.session_reflect :if={!@check} id={"#{@id}-reflect"} class="mt-4 text-ink-muted" />
      <% end %>
    </section>
    """
  end

  # "c": on the surface, a numbered ribbon of the topic's sessions over the
  # topic, the check under a hairline as stacked full-width choices, each
  # lettered so it can be named.
  defp session_card_c(assigns) do
    ~H"""
    <section
      id={@id}
      data-step-id={@step_id}
      data-variant="c"
      aria-labelledby={@topic_line && "#{@id}-topic"}
      aria-label={!@topic_line && gettext("This session")}
      aria-busy={to_string(@loading?)}
      class={["bg-surface text-ink", @class]}
    >
      <div class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1 max-sm:min-h-11">
        <p :if={@session_line} id={"#{@id}-session"} class="text-sm text-ink-muted">
          {@session_line}
        </p>
        <div :if={!@session_line} class="skeleton h-4 w-40" aria-hidden="true" />
        <.session_badge id={"#{@id}-badge"} badge={@badge} />
      </div>
      <.session_ribbon :if={@slot} slot={@slot} class="mt-2" />
      <div :if={!@slot} class="skeleton mt-2 h-6 w-full" aria-hidden="true" />
      <h3
        :if={@topic_line}
        id={"#{@id}-topic"}
        class="mt-4 text-base font-medium text-ink text-pretty"
      >
        {@topic_line}
      </h3>
      <div :if={!@topic_line} class="skeleton mt-4 h-5 w-64 max-w-full" aria-hidden="true" />
      <%= if @loading? do %>
        <.session_skeleton id={"#{@id}-skeleton"} variant="c" />
      <% else %>
        <div class="mt-2 max-w-[60ch] space-y-3 text-sm">
          <div id={"#{@id}-idea"}>
            <h4 class="font-medium text-ink">{gettext("The idea")}</h4>
            <p class="mt-1 text-ink-muted text-pretty">
              <.coach_text text={CoachText.sentence(@card.idea)} />
            </p>
          </div>
          <div id={"#{@id}-task"}>
            <h4 class="font-medium text-ink">{gettext("Your task")}</h4>
            <p class="mt-1 text-pretty"><.coach_text text={CoachText.sentence(@card.task)} /></p>
            <.session_doc :if={@doc} id={"#{@id}-doc"} doc={@doc} />
          </div>
        </div>
        <div :if={@check} id={"#{@id}-check"} class="mt-5 border-t border-line pt-4 text-sm">
          <.check_head id={@id} tally={@tally} tally_class="text-ink-muted" />
          <p id={"#{@id}-question"} class="mt-1 max-w-[60ch] text-pretty">
            <.coach_text text={@check.question} />
          </p>
          <div role="group" aria-labelledby={"#{@id}-question"} class="mt-3 grid gap-2">
            <.session_choice
              :for={choice <- @choices}
              id={"#{@id}-choice-#{choice.n}"}
              choice={choice}
              step_id={@step_id}
              slot={@slot}
              variant="c"
            />
          </div>
          <.check_result id={"#{@id}-result"} check={@check} picked={@picked} right?={@right?} />
        </div>
        <.session_reflect
          :if={!@check}
          id={"#{@id}-reflect"}
          class="mt-5 border-t border-line pt-4 text-ink-muted"
        />
      <% end %>
    </section>
    """
  end

  # What every variant shows, worked out once: the badge, the two position
  # lines, the docs link, the choices with their states and the tally.
  defp session_view(assigns) do
    %{card: card, slot: slot} = assigns
    loading? = assigns.state == :loading or is_nil(card)
    check = if loading?, do: nil, else: card.check
    picked = valid_pick(check, assigns.picked)

    [
      loading?: loading?,
      check: check,
      picked: picked,
      right?: picked != nil and picked == check.answer,
      choices: session_choices(check, picked),
      badge: session_badge_view(assigns.result, loading?, assigns.loading_label),
      topic_line: slot && topic_line(slot, assigns.topic_title, assigns.topic_count),
      session_line: slot && session_line(slot),
      doc: if(loading?, do: nil, else: doc_view(card.doc_url)),
      tally: tally_text(assigns.tally)
    ]
  end

  # A pick that points at no choice (or a card with no check) counts as none.
  defp valid_pick(%{choices: choices}, picked)
       when is_integer(picked) and picked >= 0 and picked < length(choices),
       do: picked

  defp valid_pick(_check, _picked), do: nil

  defp session_choices(nil, _picked), do: []

  defp session_choices(check, picked) do
    for {text, n} <- Enum.with_index(check.choices) do
      %{n: n, text: text, state: choice_state(n, picked, check.answer)}
    end
  end

  # nil before a pick; then :right (picked, right), :wrong (picked, not
  # right), :missed (the right answer, not picked) or :rest.
  defp choice_state(_n, nil, _answer), do: nil
  defp choice_state(n, n, n), do: :right
  defp choice_state(n, n, _answer), do: :wrong
  defp choice_state(n, _picked, n), do: :missed
  defp choice_state(_n, _picked, _answer), do: :rest

  defp session_badge_view(_result, true, label),
    do: %{status: :loading, label: label, reason: nil}

  defp session_badge_view(%Result{status: status, reason: reason}, false, _label),
    do: %{status: status, label: badge_label(status), reason: reason && CoachText.reason(reason)}

  defp session_badge_view(_result, false, _label), do: nil

  defp badge_label(:fallback), do: gettext("Standard session")
  defp badge_label(:cached), do: gettext("Saved card")
  defp badge_label(_ai), do: nil

  defp topic_line(%{topic: topic}, title, count) do
    position =
      if is_integer(count),
        do: gettext("Topic %{n} of %{count}", n: topic + 1, count: count),
        else: gettext("Topic %{n}", n: topic + 1)

    if title in [nil, ""], do: position, else: "#{position} · #{title}"
  end

  defp session_line(%{card: card, topic_sessions: sessions, kind: kind}) do
    gettext("Session %{n} of %{count}", n: card + 1, count: sessions) <> " · " <> kind_word(kind)
  end

  defp kind_word(:try), do: gettext("try it")
  defp kind_word(:use), do: gettext("use it")
  defp kind_word(_practise), do: gettext("practise")

  defp doc_view(url) do
    if DocLinks.allowed?(url) do
      url = String.trim(url)
      %{url: url, host: URI.parse(url).host}
    end
  end

  defp tally_text(%{right: right, answered: answered}) when is_integer(answered) and answered > 0,
    do: gettext("%{right} of %{answered} right", right: right, answered: answered)

  defp tally_text(_tally), do: nil

  attr :id, :string, required: true
  attr :badge, :map, default: nil
  attr :class, :any, default: nil

  defp session_badge(assigns) do
    ~H"""
    <div :if={@badge} class={@class}>
      <.ai_badge id={@id} status={@badge.status} label={@badge.label} reason={@badge.reason} />
    </div>
    """
  end

  # The topic line (the card's head) over the session line, or their
  # placeholders while the topic list itself is still on its way.
  attr :id, :string, required: true
  attr :topic_line, :string, default: nil
  attr :session_line, :string, default: nil
  attr :tint, :boolean, default: false
  attr :class, :any, default: nil
  attr :title_class, :any, default: nil
  attr :session_class, :any, default: nil

  defp session_lines(assigns) do
    ~H"""
    <div :if={@topic_line} class={@class}>
      <h3 id={"#{@id}-topic"} class={["text-pretty", @title_class]}>{@topic_line}</h3>
      <p id={"#{@id}-session"} class={@session_class}>{@session_line}</p>
    </div>
    <div :if={!@topic_line} class={["space-y-2", @class]} aria-hidden="true">
      <div class={["skeleton h-5 w-56 max-w-full", @tint && "skeleton-on-tint"]} />
      <div class={["skeleton h-4 w-32", @tint && "skeleton-on-tint"]} />
    </div>
    """
  end

  # The topic's sessions in order, the current one in bright amber and those
  # before it in the soft amber of time studied. Up to 12 sessions it is a
  # strip of numbered cells, each at most 2.5rem wide, so a short topic stays
  # a compact strip from the left edge; a longer topic is a thin bar per
  # session across the width. The session line says the same in words, so
  # the ribbon is hidden from screen readers.
  attr :slot, :map, required: true
  attr :class, :any, default: nil

  defp session_ribbon(assigns) do
    assigns = assign(assigns, :numbered?, assigns.slot.topic_sessions <= 12)

    ~H"""
    <ol
      class={["flex", if(@numbered?, do: "gap-1", else: "gap-0.5"), @class]}
      aria-hidden="true"
      data-ribbon={if(@numbered?, do: "numbered", else: "bars")}
    >
      <li
        :for={{n, at} <- ribbon_cells(@slot)}
        class={[
          "min-w-0 flex-1 rounded-chip",
          @numbered? &&
            "flex h-6 max-w-10 items-center justify-center border text-xs font-medium tabular-nums",
          @numbered? && at == :done && "border-transparent bg-sun-soft text-sun-soft-ink",
          @numbered? && at == :current && "border-primary bg-sun text-sun-ink",
          @numbered? && at == :next && "border-line text-ink-faint",
          !@numbered? && "h-1.5",
          !@numbered? && at == :done && "bg-sun",
          !@numbered? && at == :current && "bg-primary",
          !@numbered? && at == :next && "bg-line"
        ]}
      >
        {if(@numbered?, do: n)}
      </li>
    </ol>
    """
  end

  defp ribbon_cells(%{card: card, topic_sessions: sessions}) do
    for i <- 0..(sessions - 1)//1 do
      at =
        cond do
          i < card -> :done
          i == card -> :current
          true -> :next
        end

      {i + 1, at}
    end
  end

  attr :id, :string, required: true
  attr :doc, :map, required: true
  attr :tint, :boolean, default: false

  defp session_doc(assigns) do
    ~H"""
    <a
      id={@id}
      href={@doc.url}
      target="_blank"
      rel="noopener noreferrer"
      class={[
        "mt-1.5 inline-flex items-center gap-1 font-medium max-sm:min-h-11",
        if(@tint,
          do:
            "underline decoration-current/40 underline-offset-2 transition-[text-decoration-color] duration-(--motion-fast) hover:decoration-current",
          else: "link"
        )
      ]}
    >
      {gettext("Read on %{host}", host: @doc.host)}
      <.icon name="hero-arrow-top-right-on-square-mini" class="size-4 shrink-0" />
      <span class="sr-only">({gettext("opens in a new tab")})</span>
    </a>
    """
  end

  # "Quick check" with the topic's tally at the row's end.
  attr :id, :string, required: true
  attr :tally, :string, default: nil
  attr :tally_class, :any, default: nil

  defp check_head(assigns) do
    ~H"""
    <div class="flex flex-wrap items-baseline justify-between gap-x-3">
      <h4 class="font-medium">{gettext("Quick check")}</h4>
      <p :if={@tally} id={"#{@id}-tally"} class={["tabular-nums", @tally_class]}>{@tally}</p>
    </div>
    """
  end

  # One choice. Before a pick, a control on the surface; once answered, a
  # record: the pick and the right answer in their status colours with a mark,
  # the rest quieter but legible, all disabled so nothing is sent twice.
  attr :id, :string, required: true
  attr :choice, :map, required: true
  attr :step_id, :string, required: true
  attr :slot, :map, required: true
  attr :variant, :string, required: true

  defp session_choice(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click="pick_choice"
      phx-value-step={@step_id}
      phx-value-topic={@slot.topic}
      phx-value-card={@slot.card}
      phx-value-index={@choice.n}
      disabled={@choice.state != nil}
      data-state={@choice.state in [:right, :wrong, :missed] && @choice.state}
      class={[
        "press border text-left text-sm",
        "transition-[background-color,border-color,color,transform] duration-(--motion-fast) ease-out-soft",
        "disabled:cursor-default phx-click-loading:cursor-progress",
        choice_shape(@variant),
        choice_tone(@choice.state)
      ]}
    >
      <span
        :if={@variant == "c"}
        class={[
          "flex size-6 shrink-0 items-center justify-center rounded-chip border text-xs font-medium",
          if(@choice.state in [nil, :rest], do: "border-line-strong", else: "border-current/40")
        ]}
        aria-hidden="true"
      >
        <.choice_mark state={@choice.state} fallback={<<?A + @choice.n>>} />
      </span>
      <span class="min-w-0 flex-1 text-pretty">
        <.coach_text text={@choice.text} />
        <span :if={choice_said(@choice.state)} class="sr-only">({choice_said(@choice.state)})</span>
      </span>
      <.spinner class="size-4 phx-click-loading:inline-block" />
      <.choice_mark :if={@variant != "c"} state={@choice.state} />
    </button>
    """
  end

  attr :state, :atom, default: nil
  attr :fallback, :string, default: nil, doc: "shown when there's no mark (variant c's letter)"

  defp choice_mark(assigns) do
    ~H"""
    <%= case @state do %>
      <% :wrong -> %>
        <.icon name="hero-x-mark-mini" class="size-4 shrink-0" />
      <% state when state in [:right, :missed] -> %>
        <.icon name="hero-check-mini" class="size-4 shrink-0" />
      <% _ -> %>
        {@fallback}
    <% end %>
    """
  end

  defp choice_shape("a"),
    do:
      "flex min-h-10 w-full items-center justify-between gap-2 rounded-control px-3 py-2 max-sm:min-h-11"

  defp choice_shape("b"),
    do:
      "inline-flex min-h-8 max-w-full items-center gap-1.5 rounded-chip px-2.5 py-1 max-sm:min-h-11"

  defp choice_shape("c"),
    do: "flex min-h-11 w-full items-center gap-3 rounded-control px-3 py-2"

  defp choice_tone(nil), do: "border-line-strong bg-surface text-ink enabled:hover:bg-sunk"
  defp choice_tone(:right), do: "border-ok bg-ok-soft text-ok-soft-ink"
  defp choice_tone(:wrong), do: "border-danger bg-danger-soft text-danger-soft-ink"
  defp choice_tone(:missed), do: "border-ok bg-surface text-ok"
  defp choice_tone(:rest), do: "border-line bg-surface text-ink-muted"

  defp choice_said(:right), do: gettext("your pick, right")
  defp choice_said(:wrong), do: gettext("your pick, not right")
  defp choice_said(:missed), do: gettext("the right answer")
  defp choice_said(_state), do: nil

  # The status region is there from the first render, empty until the pick,
  # so what fills it is announced. Its line is there too, so the pick only
  # changes its classes: the line fades and rises in as a transition, which
  # runs when the pick lands and never when a page opens on an answered card
  # (no reveal on load); reduced motion zeroes it. On the tint its words keep
  # the tint's ink and the mark carries the colour; on the surface the lead
  # word takes it.
  attr :id, :string, required: true
  attr :check, :any, required: true
  attr :picked, :integer, default: nil
  attr :right?, :boolean, default: false
  attr :tint, :boolean, default: false

  defp check_result(assigns) do
    ~H"""
    <div id={@id} role="status" aria-atomic="true">
      <p class={[
        "flex max-w-[60ch] gap-2 text-pretty",
        "transition-[opacity,translate] duration-(--motion-base) ease-out-soft",
        if(@picked != nil, do: "mt-3 translate-y-0 opacity-100", else: "translate-y-1 opacity-0")
      ]}>
        <%= if @picked != nil do %>
          <.icon
            name={if(@right?, do: "hero-check-circle-mini", else: "hero-x-circle-mini")}
            class={["mt-0.5 size-4 shrink-0", if(@right?, do: "text-ok", else: "text-danger")]}
          />
          <span>
            <span class={["font-medium", !@tint && if(@right?, do: "text-ok", else: "text-danger")]}>
              {if(@right?, do: gettext("Right."), else: gettext("Not quite."))}
            </span>
            <.coach_text text={CoachText.sentence(@check.why)} />
          </span>
        <% end %>
      </p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :class, :any, default: nil

  defp session_reflect(assigns) do
    ~H"""
    <p id={@id} class={["flex gap-2 text-sm text-pretty", @class]}>
      <.icon name="hero-pencil-square-mini" class="mt-0.5 size-4 shrink-0" />
      {gettext("Before you log it, write down one thing you learned.")}
    </p>
    """
  end

  # The card's body while it loads, in each variant's shape: the idea, the
  # task, then the question and its choices.
  attr :id, :string, required: true
  attr :variant, :string, required: true

  defp session_skeleton(%{variant: "a"} = assigns) do
    ~H"""
    <div id={@id} class="mt-3 space-y-4" aria-hidden="true">
      <div :for={widths <- [~w(w-20 w-full w-3/5), ~w(w-20 w-full w-4/5 w-2/5)]} class="space-y-2">
        <div :for={w <- widths} class={["skeleton skeleton-on-tint h-4 max-w-[60ch]", w]} />
      </div>
      <div class="space-y-2">
        <div class="skeleton skeleton-on-tint h-4 w-24" />
        <div class="skeleton skeleton-on-tint h-4 w-3/4 max-w-[60ch]" />
        <div class="grid gap-2 pt-0.5 sm:grid-cols-2">
          <div :for={_ <- 1..4} class="skeleton skeleton-on-tint h-10 max-sm:h-11" />
        </div>
      </div>
    </div>
    """
  end

  defp session_skeleton(%{variant: "b"} = assigns) do
    ~H"""
    <div id={@id} class="mt-4" aria-hidden="true">
      <div class="grid border-y border-line sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
        <div class="space-y-2 py-3 sm:pr-5">
          <div :for={w <- ~w(w-20 w-full w-3/5)} class={["skeleton h-4", w]} />
        </div>
        <div class="space-y-2 border-t border-line py-3 sm:border-t-0 sm:border-l sm:pl-5">
          <div :for={w <- ~w(w-20 w-full w-full w-2/5)} class={["skeleton h-4", w]} />
        </div>
      </div>
      <div class="mt-4 space-y-2">
        <div class="skeleton h-4 w-24" />
        <div class="skeleton h-4 w-3/4 max-w-[60ch]" />
        <div class="flex flex-wrap gap-2 pt-0.5">
          <div
            :for={w <- ~w(w-28 w-40 w-32 w-24)}
            class={["skeleton h-8 max-sm:h-11", w]}
          />
        </div>
      </div>
    </div>
    """
  end

  defp session_skeleton(%{variant: "c"} = assigns) do
    ~H"""
    <div id={@id} class="mt-2" aria-hidden="true">
      <div class="space-y-3">
        <div :for={widths <- [~w(w-20 w-full w-3/5), ~w(w-20 w-full w-4/5)]} class="space-y-2">
          <div :for={w <- widths} class={["skeleton h-4 max-w-[60ch]", w]} />
        </div>
      </div>
      <div class="mt-5 space-y-2 border-t border-line pt-4">
        <div class="skeleton h-4 w-24" />
        <div class="skeleton h-4 w-3/4 max-w-[60ch]" />
        <div class="grid gap-2 pt-1">
          <div :for={_ <- 1..4} class="skeleton h-11" />
        </div>
      </div>
    </div>
    """
  end

  ## Replans

  @doc """
  What a replan changed, from a stored path `diff`
  (`%{"added", "removed", "moved", "delta_minutes", "delta_finish_days",
  "budget_changed"}`), set like a code diff.

  First the change in hours and finish date as one line of readings
  ("−13.6 h of study, finish 16 days sooner"), then up to three groups of
  steps: added rows on the ok tint with a "+", removed rows on the danger
  tint with a "−", and steps that moved in the order on the sunk well (the
  stored diff keeps a moved step's level, not its old place, so that's all
  a row can say). Each group's rows are one block as wide as its longest
  row. With no step changes the line says so: the same steps in the same
  order, or, when the hours moved anyway, the same steps with new
  estimates. A note says when the version was planned with a changed week.
  Diffs stored before `"budget_changed"` existed lack the key and render
  without the note. `names` maps skill keys to display names.
  """
  attr :id, :string, default: nil
  attr :diff, :map, required: true
  attr :names, :map, default: %{}
  attr :class, :any, default: nil

  def diff_list(assigns) do
    groups =
      for {key, title, sign, row} <- [
            {"added", gettext("Added"), "+", "bg-ok-soft text-ok-soft-ink"},
            {"removed", gettext("Removed"), "−", "bg-danger-soft text-danger-soft-ink"},
            {"moved", gettext("Moved in the order"), :moved, "bg-sunk text-ink-muted"}
          ],
          (items = Map.get(assigns.diff, key, [])) != [],
          do: %{key: key, title: title, sign: sign, row: row, items: items}

    minutes = assigns.diff["delta_minutes"]

    assigns =
      assign(assigns,
        groups: groups,
        hours_moved?: is_integer(minutes) and minutes != 0,
        change:
          hours_change(minutes) ++
            [{", ", :text} | finish_change(assigns.diff["delta_finish_days"])]
      )

    ~H"""
    <div id={@id} class={["space-y-2.5 text-sm", @class]}>
      <p class="text-ink-muted"><.phrase parts={@change} figure_class="text-ink" /></p>
      <p :if={@groups == []} class="text-ink-muted">
        {if @hours_moved?,
          do: gettext("Same steps in the same order; their estimates changed."),
          else: gettext("Same steps in the same order.")}
      </p>
      <p :if={@diff["budget_changed"] == true} class="text-ink-muted">
        {gettext("Planned with your updated week or deadline.")}
      </p>
      <div :for={group <- @groups}>
        <p class="text-ink-muted">{group.title}</p>
        <ul class="mt-1 w-fit max-w-full min-w-56 overflow-hidden rounded-chip">
          <li
            :for={item <- group.items}
            class={["flex items-baseline gap-2 py-1 pr-3 pl-2", group.row]}
          >
            <%= if group.sign == :moved do %>
              <.icon name="hero-arrows-up-down-micro" class="size-3.5 shrink-0 self-center" />
            <% else %>
              <span class="w-3.5 shrink-0 text-center font-mono" aria-hidden="true">
                {group.sign}
              </span>
            <% end %>
            <span class="min-w-0 wrap-break-word">
              <span class="font-medium">{Map.get(@names, item["key"], item["key"])}</span>
              {gettext("to")} {Format.level_name(item["to"])}
            </span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  # The change in study time as phrase parts: a signed reading ("+1.5 h" of
  # study), or "no change" in words.
  defp hours_change(minutes) when is_integer(minutes) and minutes != 0,
    do: [{Format.signed_duration_parts(minutes), :figure}, {" " <> gettext("of study"), :text}]

  defp hours_change(_minutes),
    do: [{Format.signed_duration(0) <> " " <> gettext("in study time"), :text}]

  # The change in finish date as phrase parts, in `Format.days_shift_parts/1`'s
  # words with the count a reading: "finish 16 days sooner", "same finish
  # date", "no finish date".
  defp finish_change(days) do
    case Format.days_shift_parts(days) do
      {:days, count, direction} ->
        [{gettext("finish") <> " ", :text}, {count, :figure}, {" " <> direction, :text}]

      {:text, text} ->
        [{text, :text}]
    end
  end

  ## Timeline

  @doc """
  A vertical timeline: a trail on one 1px spine. Each `:item` has a `state`
  that marks its node.

  Steps: `:done` an ok check, `:current` the bright amber, `:pending` an
  open square, `:skipped` a dashed one; the spine after a done item turns
  ok. Versions (what the planner wrote): `:active`, the version in force, a
  solid cool point, and `:superseded`, an earlier one, a smaller solid
  point in the strong line colour (filled means past; never hollow, which
  would read as an unchecked box). A point sits on an unbroken spine level
  with the item's first line (24 px), so a trail of versions reads as a
  log, not as a list of checkboxes. Keep one kind per timeline.
  """
  attr :id, :string, required: true
  attr :class, :any, default: nil

  slot :item, required: true do
    attr :id, :string
    attr :state, :atom, values: [:done, :current, :pending, :skipped, :active, :superseded]
  end

  def timeline(assigns) do
    ~H"""
    <ol id={@id} class={["relative", @class]}>
      <li :for={item <- @item} id={item[:id]} class="group relative flex gap-4 pb-6 last:pb-0">
        <span
          class={[
            "absolute left-3 w-px -translate-x-1/2 group-last:hidden",
            if(point?(item[:state]), do: "top-3 -bottom-3", else: "top-7 bottom-0"),
            item[:state] == :done && "bg-ok",
            item[:state] != :done && "bg-line-strong"
          ]}
          aria-hidden="true"
        />
        <%= if point?(item[:state]) do %>
          <span
            class="relative z-[1] flex size-6 shrink-0 items-center justify-center"
            aria-hidden="true"
          >
            <span class={[
              "block",
              item[:state] == :active && "size-3 bg-cool",
              item[:state] == :superseded && "size-1.5 bg-line-strong"
            ]} />
          </span>
        <% else %>
          <span
            class={[
              "relative z-[1] mt-1 flex size-6 shrink-0 items-center justify-center rounded-chip border",
              item[:state] == :done && "border-ok bg-ok-soft text-ok-soft-ink",
              item[:state] == :current && "border-primary bg-sun",
              item[:state] in [:pending, nil] && "border-line-strong bg-surface",
              item[:state] == :skipped && "border-dashed border-line-strong bg-canvas"
            ]}
            aria-hidden="true"
          >
            <.icon :if={item[:state] == :done} name="hero-check-micro" class="size-3.5" />
          </span>
        <% end %>
        <div class="min-w-0 flex-1">{render_slot(item)}</div>
      </li>
    </ol>
    """
  end

  defp point?(state), do: state in [:active, :superseded]

  ## Choice controls

  @doc """
  A segmented choice, for example the pace switcher. Each option is a
  button with `aria-pressed` and the id `"<id>-<value>"`; clicking sends
  `event` with the option's value as `"option"` (a button's own `value`
  would win over `phx-value-value`, so that name is avoided). The chosen
  option takes the amber edge and tint; the `detail` (a finish date) is a
  reading. On phones the options stack as rows, the detail at the right, so
  a full date fits.

  `size={:sm}` is a compact switch for short labels with no detail (Gaps'
  List / Graph): one row of equal options, 32 px tall like a small button
  and 44 px on phones.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :event, :string, required: true
  attr :selected, :any, required: true
  attr :size, :atom, default: :default, values: [:default, :sm]
  attr :class, :any, default: nil

  slot :option, required: true do
    attr :value, :any, required: true
    attr :detail, :string
  end

  def segmented(assigns) do
    assigns = assign(assigns, :option_classes, @option_classes)

    ~H"""
    <div
      id={@id}
      role="group"
      aria-label={@label}
      class={[
        if(@size == :sm,
          do: "inline-grid auto-cols-fr grid-flow-col gap-1",
          else: "grid gap-1 sm:auto-cols-fr sm:grid-flow-col"
        ),
        @class
      ]}
    >
      <button
        :for={opt <- @option}
        id={"#{@id}-#{opt.value}"}
        type="button"
        phx-click={@event}
        phx-value-option={opt.value}
        aria-pressed={to_string(to_string(opt.value) == to_string(@selected))}
        class={[
          "min-w-0 items-center rounded-control border text-sm",
          if(@size == :sm,
            do: "flex h-8 justify-center px-3 max-sm:h-11",
            else: [
              "flex min-h-12 justify-between gap-3 px-3 py-1.5",
              "sm:flex-col sm:justify-center sm:gap-0 sm:px-2"
            ]
          ),
          @option_classes,
          "not-aria-pressed:hover:bg-sunk hover:text-ink active:translate-y-px",
          "aria-pressed:border-primary aria-pressed:bg-sun-soft aria-pressed:text-sun-soft-ink aria-pressed:shadow-selected",
          "phx-click-loading:cursor-progress"
        ]}
      >
        <span class="inline-flex items-center gap-1.5 font-medium">
          <.spinner class="size-3.5 phx-click-loading:inline-block" />
          {render_slot(opt)}
        </span>
        <.reading :if={opt[:detail]} text={opt.detail} class="max-w-full truncate text-xs" />
      </button>
    </div>
    """
  end

  @doc """
  Picks study days (ISO 1 = Monday .. 7 = Sunday) as toggle chips backed by
  checkboxes, posting `name[]` values. A chosen day takes the amber edge,
  the tint and a check mark (from `sm`; on a phone the seven days share
  one row of equal cells, which leaves no room for it). Once used, a field
  with errors marks every day `aria-invalid` (a danger edge), described by
  the message under them.
  """
  attr :id, :string, required: true
  attr :field, Phoenix.HTML.FormField, required: true

  def day_picker(assigns) do
    indexed = indexed_errors(assigns.id, field_errors(assigns.field))

    assigns =
      assign(assigns,
        option_classes: @option_classes,
        selected: Enum.map(assigns.field.value || [], &to_level/1),
        indexed_errors: indexed,
        invalid: indexed != [] && "true",
        described_by: described_by(indexed)
      )

    ~H"""
    <div id={@id}>
      <input type="hidden" name={@field.name <> "[]"} value="" />
      <div class="grid grid-cols-7 gap-1 sm:max-w-md sm:gap-1.5">
        <label
          :for={day <- 1..7}
          class={[
            "group flex h-10 min-w-0 cursor-pointer items-center justify-center gap-1 rounded-control border px-1 text-sm font-medium max-sm:h-11 sm:px-2",
            @option_classes,
            "hover:bg-sunk hover:text-ink active:translate-y-px",
            "has-checked:border-primary has-checked:bg-sun-soft has-checked:text-sun-soft-ink has-checked:shadow-selected",
            "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary",
            "has-aria-invalid:border-danger has-aria-invalid:has-focus-visible:outline-danger"
          ]}
        >
          <input
            type="checkbox"
            name={@field.name <> "[]"}
            value={day}
            checked={day in @selected}
            aria-invalid={@invalid}
            aria-describedby={@described_by}
            class="sr-only"
          />
          <.icon
            name="hero-check-micro"
            class="hidden size-3.5 shrink-0 sm:group-has-checked:inline-block"
          />
          {Format.weekday(day)}
        </label>
      </div>
      <.error :for={{msg, error_id} <- @indexed_errors} id={error_id}>{msg}</.error>
    </div>
    """
  end

  ## The demo

  @doc """
  "Try the demo": a form that posts to `/demo`, which creates a guest
  seeded as Alex and logs it in. It carries the browser's local date
  (`data-local-date`, which `app.js` fills on submit), so the guest's plan
  starts on the visitor's today.
  """
  attr :id, :string, required: true, doc: "the form's id"
  attr :button_id, :string, required: true
  attr :variant, :string, default: "secondary"
  attr :size, :string, default: "md"
  attr :class, :any, default: nil

  def demo_form(assigns) do
    ~H"""
    <.form for={%{}} id={@id} action={~p"/demo"} method="post" class={@class}>
      <input type="hidden" name="today" value="" data-local-date />
      <.button id={@button_id} type="submit" variant={@variant} size={@size}>
        {gettext("Try the demo")}
      </.button>
    </.form>
    """
  end

  ## Overlays and feedback

  @doc """
  A modal sheet: a bottom sheet on phones, a centred dialog on wider
  screens. Focus is trapped inside, Escape and clicking outside close it.
  It sits above the flash toasts (z 60 to their 50), so a toast never
  covers a sheet's actions; on phones the actions stack in their DOM order.
  The `actions` render at the end of the content, so a confirmation's first
  action (put the safe one first) takes focus when the sheet opens.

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
      class="relative z-[60] hidden"
    >
      <div id={"#{@id}-bg"} class="fixed inset-0 bg-ink/40" aria-hidden="true" />
      <div
        class="fixed inset-0 overflow-y-auto"
        aria-labelledby={"#{@id}-title"}
        role="dialog"
        aria-modal="true"
        tabindex="0"
      >
        <div class="flex min-h-full items-end justify-center sm:items-center sm:p-6">
          <%!-- The trap's own box never scrolls: a scrolling box can take
               focus, and focus_wrap focuses its box once shown, which would
               send the next Tab round to the last control. The inner box
               scrolls, out of the tab order. --%>
          <.focus_wrap
            id={"#{@id}-container"}
            phx-window-keydown={JS.exec("data-cancel", to: "##{@id}")}
            phx-key="escape"
            phx-click-away={JS.exec("data-cancel", to: "##{@id}")}
            class="relative w-full max-w-lg rounded-t-sheet bg-surface shadow-float sm:rounded-sheet"
          >
            <div
              id={"#{@id}-scroll"}
              tabindex="-1"
              class={[
                "max-h-[92dvh] overflow-y-auto rounded-t-sheet p-5 sm:rounded-sheet sm:p-6",
                "pb-[max(1.25rem,env(safe-area-inset-bottom))]"
              ]}
            >
              <div class="mb-4 flex items-start justify-between gap-4">
                <h2 id={"#{@id}-title"} class="pt-1 font-display text-xl text-ink">
                  {render_slot(@title)}
                </h2>
                <button
                  type="button"
                  phx-click={JS.exec("data-cancel", to: "##{@id}")}
                  class={[
                    "press -mt-1 -mr-2 flex size-9 shrink-0 items-center justify-center rounded-control max-sm:size-11",
                    "text-ink-muted transition-[background-color,color,transform] duration-(--motion-fast)",
                    "hover:bg-sunk hover:text-ink active:bg-sunk"
                  ]}
                  aria-label={gettext("Close")}
                >
                  <.icon name="hero-x-mark" class="size-5" />
                </button>
              </div>
              <%!-- The actions sit inside the content, so show_sheet's
                   focus_first reaches the first of them (the safe choice)
                   when the content above holds no control. --%>
              <div id={"#{@id}-content"}>
                {render_slot(@inner_block)}
                <div
                  :if={@actions != []}
                  class="mt-6 flex flex-col gap-2 sm:flex-row sm:justify-end"
                >
                  {render_slot(@actions)}
                </div>
              </div>
            </div>
          </.focus_wrap>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  Opens a `sheet/1` by id. It first remembers what had focus (`:focus`: the
  control that opened it, whether by a click that pushed an event or by a
  JS command), so closing the sheet returns focus there.
  """
  def show_sheet(js \\ %JS{}, id) when is_binary(id) do
    js
    |> JS.push_focus(to: ":focus")
    |> JS.show(to: "##{id}")
    |> JS.show(
      to: "##{id}-bg",
      time: CoreComponents.motion_ms(:base),
      transition:
        {"transition-opacity ease-out-soft duration-(--motion-base)", "opacity-0", "opacity-100"}
    )
    |> JS.show(
      to: "##{id}-container",
      time: CoreComponents.motion_ms(:base),
      transition:
        {"transition-[opacity,transform] ease-out-soft duration-(--motion-base)",
         "opacity-0 translate-y-6 sm:translate-y-2 sm:scale-[0.98]",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
    |> JS.add_class("overflow-hidden", to: "body")
    |> JS.focus_first(to: "##{id}-content")
  end

  @doc "Closes a `sheet/1` by id, and returns focus to what opened it."
  def hide_sheet(js \\ %JS{}, id) do
    js
    |> JS.hide(
      to: "##{id}-bg",
      time: CoreComponents.motion_ms(:fast),
      transition:
        {"transition-opacity ease-in-soft duration-(--motion-fast)", "opacity-100", "opacity-0"}
    )
    |> JS.hide(
      to: "##{id}-container",
      time: CoreComponents.motion_ms(:fast),
      transition:
        {"transition-[opacity,transform] ease-in-soft duration-(--motion-fast)",
         "opacity-100 translate-y-0", "opacity-0 translate-y-4"}
    )
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("overflow-hidden", to: "body")
    |> JS.pop_focus()
  end

  @doc """
  An in-page confirmation that something happened, for example "Step
  done". Flash messages use the same look through `flash/1`; an in-page
  toast doesn't float, so it casts no shadow.

  `inset` draws it as the last zone of a panel, below the controls that
  caused it, so it never pushes them away: no edge or radius of its own,
  only a line above (the caller sets the padding to the panel's). Its
  `kind` is on `data-kind`, for tests and styles that ask what it says.

  It is a live region (`status`, or `alert` for an error), which a screen
  reader may not announce when it is inserted already filled. `live={false}`
  drops the role, for a caller that announces the text itself (a status
  region on the page from the start, or a control focus moves to that
  points at the text), so it is read once.
  """
  attr :id, :string, default: nil
  attr :kind, :atom, default: :info, values: [:info, :success, :warn, :error]
  attr :title, :string, default: nil
  attr :inset, :boolean, default: false
  attr :live, :boolean, default: true, doc: "false: no live-region role"
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def toast(assigns) do
    ~H"""
    <div
      id={@id}
      role={@live && if(@kind == :error, do: "alert", else: "status")}
      data-kind={@kind}
      class={[
        "flex items-start gap-3 px-4 py-3 text-sm motion-safe:animate-rise",
        if(@inset, do: "border-t", else: "rounded-card border"),
        @kind == :info && "border-line bg-surface text-ink",
        @kind == :success && "border-ok-soft bg-ok-soft text-ok-soft-ink",
        @kind == :warn && "border-warn-soft bg-warn-soft text-warn-soft-ink",
        @kind == :error && "border-danger-soft bg-danger-soft text-danger-soft-ink",
        @class
      ]}
    >
      <.icon name={toast_icon(@kind)} class="mt-0.5 size-5 shrink-0" />
      <div class="min-w-0">
        <p :if={@title} class="font-medium">{@title}</p>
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
    <div class={["space-y-2.5", @class]} role="status" aria-label={@label} aria-busy="true">
      <div
        :for={n <- 1..@lines}
        class="skeleton h-3.5"
        style={"width: #{if n == @lines and @lines > 1, do: 60, else: 100}%"}
      />
    </div>
    """
  end

  @doc """
  The rows of a ledger while it loads, in the loaded rows' shape so nothing
  jumps when they arrive: an optional step marker, the text lines (`lines`,
  each a height and width, the first the name), and the right-hand column:
  `aside` `:hours` (a reading over a small bar; under the text on phones
  unless `hours_from_sm`), `:date` (one short line) or `nil`, then the
  remove button's place when `remove`. Render it inside the surface that
  frames the rows (`divide-y`): it returns the rows only. Each row is
  `data-skeleton="row"` and each placeholder names the part it stands for
  (`data-part` `marker`, `line`, `hours`, `date` or `remove`).
  """
  attr :count, :integer, default: 4
  attr :marker, :boolean, default: true, doc: "the step marker's square"
  attr :lines, :list, default: ["h-5 w-40", "mt-2.5 h-3.5 w-28"]
  attr :aside, :atom, default: :hours, values: [:hours, :date, nil]
  attr :hours_from_sm, :boolean, default: false, doc: "hide the hours column on phones"
  attr :remove, :boolean, default: false, doc: "leave the remove button's place"
  attr :class, :any, default: "py-4"

  def skeleton_rows(assigns) do
    ~H"""
    <div
      :for={_ <- 1..@count//1}
      data-skeleton="row"
      class={["flex gap-3 px-4 sm:gap-6 sm:px-5", @class]}
    >
      <div :if={@marker} data-part="marker" class="skeleton size-7 shrink-0" />
      <div class="min-w-0 flex-1">
        <div :for={line <- @lines} data-part="line" class={["skeleton max-w-full", line]} />
      </div>
      <div
        :if={@aside == :hours}
        data-part="hours"
        class={["w-16 sm:w-28", @hours_from_sm && "hidden sm:block"]}
      >
        <div class="skeleton ml-auto h-4 w-14" />
        <div class="skeleton mt-3 h-2 w-full" />
      </div>
      <div :if={@aside == :date} data-part="date" class="skeleton h-3.5 w-20" />
      <div :if={@remove} data-part="remove" class="skeleton size-6 shrink-0" />
    </div>
    """
  end

  @doc """
  What to show when there is nothing yet, with the one action that fixes
  it: a quiet, unfilled frame with the icon beside the title, left-aligned.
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
      class={["rounded-card border border-line px-5 py-6 sm:px-6", @class]}
    >
      <div class="flex items-start gap-3">
        <.icon name={@icon} class="mt-0.5 size-5 shrink-0 text-ink-faint" />
        <div class="min-w-0">
          <h2 class="font-display text-lg text-ink">{@title}</h2>
          <div :if={@inner_block != []} class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
            {render_slot(@inner_block)}
          </div>
          <div :if={@actions != []} class="mt-4 flex flex-wrap gap-2">
            {render_slot(@actions)}
          </div>
        </div>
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
  small, but a transparent pseudo-element makes the tap target 44 px. While
  LiveView waits on its click, the cross turns into a turning arrow.
  """
  attr :label, :string, required: true
  attr :rest, :global, include: ~w(phx-click phx-value-key disabled)

  def remove_button(assigns) do
    ~H"""
    <button
      type="button"
      class={[
        "press relative flex size-6 shrink-0 items-center justify-center rounded-chip after:absolute after:-inset-2.5",
        "text-current/70 transition-[background-color,color,transform] duration-(--motion-fast)",
        "hover:bg-ink/10 hover:text-current active:bg-ink/15",
        "disabled:cursor-not-allowed disabled:opacity-55",
        "phx-click-loading:cursor-progress phx-click-loading:text-current"
      ]}
      aria-label={@label}
      {@rest}
    >
      <.icon name="hero-x-mark-mini" class="size-4 phx-click-loading:hidden" />
      <.spinner />
    </button>
    """
  end

  @chaos_options [
    none: "Off",
    timeout: "Timeout",
    rate_limited: "Rate limit (429)",
    overloaded: "Overloaded (529)",
    malformed_json: "Malformed JSON",
    off_graph: "Skill outside the catalog",
    refusal: "Refusal"
  ]

  @chaos_short %{
    none: "off",
    timeout: "timeout",
    rate_limited: "429",
    overloaded: "529",
    malformed_json: "malformed JSON",
    off_graph: "unknown skill",
    refusal: "refusal"
  }

  # On phones the chip leaves 42 px for its label: these two get shorter
  # words there (the others already fit).
  @chaos_phone %{malformed_json: "JSON", off_graph: "off-list"}

  @doc """
  The demo's chaos control: a compact chip in the top bar that always names
  the active fault ("Chaos: 429"), with the options in a dropdown below the
  bar, like the account menu. Escape and a click outside close it and
  focus returns to the chip. `chaos` is `%{fault: atom}`; the
  `UformWeb.ChaosHook` handles `set_chaos`. `Layouts.app` renders it when
  its `chaos` attr is set.
  """
  attr :chaos, :map, required: true

  def chaos_panel(assigns) do
    assigns =
      assigns
      |> assign(:options, @chaos_options)
      |> assign(:short, Map.fetch!(@chaos_short, assigns.chaos.fault))
      |> assign(:phone, Map.get(@chaos_phone, assigns.chaos.fault))

    ~H"""
    <div
      id="chaos-panel"
      class="relative min-w-0 shrink-[3]"
      phx-click-away={hide_chaos()}
      phx-window-keydown={escape_chaos()}
      phx-key="escape"
    >
      <%!-- Beside the tabs (`shell:`) the chip is as wide as its widest label,
           "malformed JSON" (175 px), so switching faults never moves its
           edge; the chevron keeps to the right end. --%>
      <button
        id="chaos-toggle"
        type="button"
        phx-click={toggle_chaos()}
        aria-expanded="false"
        aria-controls="chaos-options"
        title={"Chaos: #{@short}"}
        class={[
          "peer press group flex h-9 w-full max-w-20 min-w-0 items-center gap-1 rounded-control border border-line-strong bg-surface px-2",
          "text-sm font-medium text-ink transition-[background-color,transform] duration-(--motion-fast) ease-out-soft",
          "max-sm:h-11 max-sm:text-xs sm:max-w-56 sm:gap-1.5 sm:px-2.5 shell:min-w-44",
          "hover:bg-sunk aria-expanded:bg-sunk"
        ]}
      >
        <.icon name="hero-bolt-mini" class="size-4 shrink-0 text-primary" />
        <%!-- A phone label is for the eye only: screen readers get the short one. --%>
        <span id="chaos-state" class="min-w-0 truncate whitespace-nowrap">
          <span class="sr-only sm:not-sr-only shell:sr-only">Chaos: </span>
          <span class={@phone && "max-sm:sr-only"}>{@short}</span>
          <span :if={@phone} class="sm:hidden" aria-hidden="true">{@phone}</span>
        </span>
        <.icon
          name="hero-chevron-down-mini"
          class="ml-auto size-4 shrink-0 text-ink-muted transition-transform duration-(--motion-fast) ease-out-soft group-aria-expanded:rotate-180 max-sm:hidden"
        />
      </button>
      <%!-- Shown by a rule on the chip's state (`peer-aria-expanded:`), so it
           must stay the chip's later sibling. It turns visible at once on
           opening (the open state leaves `visibility` out of its transition,
           so a Tab right after Enter lands in it) and fades and slides in
           like the account menu; closing fades on `ease-in-soft` and
           `invisible` waits for the fade. Reduced motion zeroes the token. --%>
      <div
        id="chaos-options"
        class={[
          "z-50 rounded-card bg-surface p-3 shadow-float",
          "invisible -translate-y-1 opacity-0 transition-[opacity,translate,visibility] duration-(--motion-fast) ease-in-soft",
          "peer-aria-expanded:visible peer-aria-expanded:translate-y-0 peer-aria-expanded:opacity-100 peer-aria-expanded:ease-out-soft",
          "peer-aria-expanded:transition-[opacity,translate]",
          "max-sm:fixed max-sm:inset-x-4 max-sm:top-16 sm:absolute sm:right-0 sm:mt-2 sm:w-72"
        ]}
      >
        <.form for={%{}} id="chaos-form" phx-change="set_chaos">
          <fieldset>
            <legend class="text-sm text-ink-muted">
              <.tag tone="neutral" class="mr-1">Demo only</.tag>
              Make AI calls fail on purpose. Anything the AI writes falls back and the app keeps working.
            </legend>
            <div class="mt-2 grid gap-1">
              <label
                :for={{fault, label} <- @options}
                for={"chaos-#{fault}"}
                class={[
                  "flex min-h-11 cursor-pointer items-center gap-3 rounded-control px-3 py-2",
                  "transition-[background-color] duration-(--motion-fast) ease-out-soft",
                  "not-has-checked:hover:bg-sunk",
                  "has-checked:bg-sun-soft has-checked:text-sun-soft-ink has-checked:shadow-selected"
                ]}
              >
                <input
                  type="radio"
                  id={"chaos-#{fault}"}
                  name="fault"
                  value={fault}
                  checked={@chaos.fault == fault}
                  class="size-4 shrink-0 cursor-pointer accent-(--color-primary)"
                />
                <span class="text-sm">{label}</span>
              </label>
            </div>
          </fieldset>
        </.form>
      </div>
    </div>
    """
  end

  # Only the chip's `aria-expanded` changes; the dropdown's visibility is a
  # CSS rule on it (`peer-aria-expanded:visible`), so the two can't drift apart.
  defp toggle_chaos,
    do: JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#chaos-toggle")

  defp hide_chaos(js \\ %JS{}),
    do: JS.set_attribute(js, {"aria-expanded", "false"}, to: "#chaos-toggle")

  # Escape closes an open dropdown and returns focus to the chip; closed, the
  # selector matches nothing and focus stays put.
  defp escape_chaos do
    JS.focus(to: "#chaos-toggle[aria-expanded=true]") |> hide_chaos()
  end
end
