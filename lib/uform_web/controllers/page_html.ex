defmodule UformWeb.PageHTML do
  @moduledoc """
  The landing page, rendered by `UformWeb.PageController`. Everything it
  shows of the product is the demo persona's real plan (`Uform.Demo.plan/2`):
  the hero's slice of the path and the four panels below it.

  See the `page_html` directory for the templates.
  """
  use UformWeb, :html

  alias Uform.Demo.Personas
  alias Uform.Planning.{Diff, Estimator, Outcome, Plan, Replanner, Schedule, Step}
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.PlanText

  embed_templates "page_html/*"

  # The hero's slice of Alex's path: a prerequisite chain (Phoenix needs
  # Elixir, Phoenix LiveView needs Phoenix) ending in the step that React
  # shortens the most, which opens to its transfer reading.
  @hero_keys ~w(elixir phoenix liveview)
  @lead_key "liveview"

  @doc """
  What the page shows, from the demo plan `outcome` and the same plan with
  one skill dropped (`dropped`), as of `today`:

    * `hero`: the path's total and step count, the slice of its steps in
      the planner's own order (with the steps between them named, so it
      reads as an excerpt), the step that opens to its transfer reading,
      and the first skipped step;
    * `transfers`: every step a known skill shortens, biggest saving first;
    * `goal` and `known`: where Alex is heading, and the skills the
      savings come from with Alex's levels;
    * `week`: the study days, the sessions a day and the finish date;
    * `change`: what dropping the skill changes, as a stored-diff map.
  """
  @spec page(Outcome.t(), Outcome.t(), Date.t()) :: map()
  def page(%Outcome{plan: plan} = outcome, %Outcome{} = dropped, %Date{} = today) do
    catalog = Catalog.dev()
    alex = Personas.alex()
    {:ok, template} = Catalog.goal_template(catalog, alex.goal_template)
    schedule = schedule(outcome, alex.availability.pace)

    %{
      today: today,
      names: catalog |> Graph.new() |> PlanText.names(),
      hero: hero(plan),
      transfers:
        plan.steps |> Enum.filter(& &1.transfer_from) |> Enum.sort_by(& &1.discount, :desc),
      goal: template.title,
      known: known(plan, alex.levels),
      week: %{
        study_days: alex.availability.study_days,
        sessions: div(schedule.daily_minutes, alex.availability.session_minutes),
        session_minutes: alex.availability.session_minutes,
        daily_minutes: schedule.daily_minutes,
        finish_on: schedule.finish_on
      },
      change: change(outcome, dropped, alex.availability.pace)
    }
  end

  defp hero(%Plan{} = plan) do
    %{
      total_minutes: plan.total_minutes,
      step_count: length(plan.steps),
      rows: hero_rows(plan.steps),
      lead: @lead_key,
      skipped: List.first(plan.skipped)
    }
  end

  # The hero's steps in path order, each run of steps left out between two
  # of them as one `{:gap, steps}` row. Steps before the first and after
  # the last are left out without a row: the numbers and the step count say so.
  defp hero_rows(steps) do
    {rows, _gap} =
      Enum.reduce(steps, {[], []}, fn %Step{key: key} = step, {rows, gap} ->
        cond do
          key in @hero_keys and rows != [] and gap != [] ->
            {[{:step, step}, {:gap, Enum.reverse(gap)} | rows], []}

          key in @hero_keys ->
            {[{:step, step} | rows], []}

          rows != [] ->
            {rows, [step | gap]}

          true ->
            {rows, gap}
        end
      end)

    Enum.reverse(rows)
  end

  # The skills the plan's savings come from, with Alex's levels, highest first.
  defp known(%Plan{} = plan, levels) do
    for(%Step{transfer_from: key} <- plan.steps ++ plan.skipped, key, uniq: true, do: key)
    |> Enum.map(&{&1, Map.get(levels, &1, 0)})
    |> Enum.sort_by(fn {_key, level} -> level end, :desc)
  end

  defp change(%Outcome{} = outcome, %Outcome{} = dropped, pace) do
    before = schedule(outcome, pace)
    after_drop = schedule(dropped, pace)

    %Diff{} =
      diff =
      Replanner.diff(
        outcome.plan.steps,
        dropped.plan.steps,
        before.finish_on,
        after_drop.finish_on
      )

    %{
      dropped: for({key, _to} <- diff.removed, do: key),
      diff: %{
        "added" => encode_ids(diff.added),
        "removed" => encode_ids(diff.removed),
        "moved" => encode_ids(diff.moved),
        "delta_minutes" => diff.delta_minutes,
        "delta_finish_days" => diff.delta_finish_days
      }
    }
  end

  defp encode_ids(ids), do: Enum.map(ids, fn {key, to} -> %{"key" => key, "to" => to} end)

  defp schedule(%Outcome{paces: paces}, pace) do
    {:ok, %Schedule{} = schedule} = Map.fetch!(paces, pace)
    schedule
  end

  # "Needs Elixir and SQL", or nil for a step that needs nothing.
  defp needs(%Step{requires: []}, _names), do: nil

  defp needs(%Step{requires: keys}, names),
    do: "Needs " <> PlanText.join(Enum.map(keys, &PlanText.skill_name(names, &1)))

  # "−10%": what years of experience take off an estimate, or nil.
  defp experience(%Step{experience_factor: factor}) when factor < 1.0,
    do: "−#{round((1.0 - factor) * 100)}%"

  defp experience(_step), do: nil

  # The skip threshold, "30 min", for a skipped step's reason.
  defp skip_below, do: Format.duration(Estimator.skip_below_minutes())

  # A duration as an instrument reading in the mono: hours always with one
  # decimal ("11.0 h", so a column of readings lines up), minutes under an
  # hour. The last whole digit and the point sit in `tracking-point`, which
  # closes the mono's full-width point, and the space before the unit is
  # the body face's, a third as wide as the mono's. The text still reads
  # "6.4 h". `unit_class` sizes the unit apart from the value.
  attr :minutes, :integer, required: true
  attr :class, :any, default: nil
  attr :unit_class, :any, default: nil

  defp reading(assigns) do
    assigns = assign(assigns, reading_parts(assigns.minutes))

    ~H"""
    <span class={["font-mono whitespace-nowrap tabular-nums", @class]} phx-no-format><%= if @tenth do %>{@lead}<span class="tracking-point">{@last}.</span>{@tenth}<% else %>{@whole}<% end %><span class={@unit_class}><span class="font-sans"> </span>{@unit}</span></span>
    """
  end

  defp reading_parts(minutes) when minutes < 60,
    do: %{whole: Integer.to_string(minutes), tenth: nil, lead: nil, last: nil, unit: "min"}

  defp reading_parts(minutes) do
    [whole, tenth] =
      (round(minutes / 6) / 10) |> :erlang.float_to_binary(decimals: 1) |> String.split(".")

    {lead, last} = String.split_at(whole, -1)
    %{whole: whole, tenth: tenth, lead: lead, last: last, unit: "h"}
  end

  # Measured text that isn't a duration (a finish date) in the mono, with
  # the body face's narrower spaces between its words.
  attr :text, :string, required: true
  attr :class, :any, default: nil

  defp measured(assigns) do
    assigns = assign(assigns, :words, Enum.with_index(String.split(assigns.text, " ")))

    ~H"""
    <span class={["font-mono whitespace-nowrap tabular-nums", @class]} phx-no-format><%= for {word, i} <- @words do %><span :if={i > 0} class="font-sans"> </span>{word}<% end %></span>
    """
  end
end
