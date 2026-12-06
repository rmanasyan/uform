defmodule UformWeb.PageHTML do
  @moduledoc """
  The landing page, rendered by `UformWeb.PageController`. Everything it
  shows of the product is the demo persona's real plan, shaped by
  `Uform.Demo.landing/1`: the hero's slice of the path and the four panels
  below it. This module only presents it.

  See the `page_html` directory for the templates.
  """
  use UformWeb, :html

  alias Uform.Planning.Step
  alias UformWeb.PlanText

  embed_templates "page_html/*"

  # "Needs Elixir and SQL", or nil for a step that needs nothing.
  defp needs(%Step{requires: []}, _names), do: nil

  defp needs(%Step{requires: keys}, names),
    do: "Needs " <> PlanText.join(Enum.map(keys, &PlanText.skill_name(names, &1)))
end
