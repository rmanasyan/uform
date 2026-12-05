defmodule UformWeb.PageHTML do
  @moduledoc """
  The landing page, rendered by `UformWeb.PageController`. Its hero draws
  a slice of the demo persona's real path (`Uform.Demo.plan/1`).

  See the `page_html` directory for the templates.
  """
  use UformWeb, :html

  alias Uform.Planning.{Plan, Step}
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.PlanText

  embed_templates "page_html/*"

  # The hero's slice of Alex's path: a prerequisite chain (Phoenix needs
  # Elixir, Phoenix LiveView needs Phoenix) ending in the step that React
  # shortens the most, which opens to its transfer reading.
  @hero_keys ~w(elixir phoenix liveview)
  @lead_key "liveview"

  @doc """
  What the hero shows of `plan` (the demo plan): the path's total and step
  count, the slice of its steps in the planner's own order, the key of the
  step that opens to its transfer reading, the first skipped step, and the
  skill names the rows need.
  """
  @spec hero(Plan.t()) :: map()
  def hero(%Plan{} = plan) do
    %{
      total_minutes: plan.total_minutes,
      step_count: length(plan.steps),
      steps: for(%Step{key: key} = step <- plan.steps, key in @hero_keys, do: step),
      lead: @lead_key,
      skipped: List.first(plan.skipped),
      names: Catalog.dev() |> Graph.new() |> PlanText.names()
    }
  end

  # "Needs Elixir and SQL", or nil for a step that needs nothing.
  defp needs(%Step{requires: []}, _names), do: nil

  defp needs(%Step{requires: keys}, names),
    do: "Needs " <> PlanText.join(Enum.map(keys, &PlanText.skill_name(names, &1)))

  # A duration as a reading: its value ("6.4") and its unit ("h"), so the
  # unit can sit smaller beside the value.
  defp value(minutes), do: minutes |> Format.duration() |> String.split(" ", parts: 2) |> hd()

  defp unit(minutes),
    do: minutes |> Format.duration() |> String.split(" ", parts: 2) |> List.last()

  # "−10%": what years of experience take off an estimate, or nil.
  defp experience(%Step{experience_factor: factor}) when factor < 1.0,
    do: "−#{round((1.0 - factor) * 100)}%"

  defp experience(_step), do: nil
end
