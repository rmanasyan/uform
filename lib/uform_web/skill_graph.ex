defmodule UformWeb.SkillGraph do
  @moduledoc """
  Turns what the Gaps screen knows about a goal into the nodes and edges
  `UformWeb.GraphLayout` places. Pure: plain maps in, plain lists out.

  Each skill gets a tone: `:goal` for the goal's own gaps, `:gap` for the
  gaps they build on, `:known` for skills already met or skipped by the
  planner, and `:excluded` for skills the learner removed. An edge runs from
  a prerequisite to the skill that builds on it.
  """

  alias UformWeb.{Format, GraphLayout, PlanText}

  @type gaps :: %{
          required(:for_goal) => [Uform.Planning.Requirement.t()],
          required(:needed_first) => [Uform.Planning.Requirement.t()],
          required(:met) => [Uform.Planning.Requirement.t()],
          required(:skipped) => [Uform.Planning.Step.t()],
          required(:removed) => [%{key: String.t(), needed_by: [String.t()] | nil}],
          required(:steps) => %{String.t() => Uform.Planning.Step.t()},
          required(:names) => %{String.t() => String.t()},
          optional(atom()) => any()
        }

  @doc """
  The nodes and edges for the Gaps screen's assigns. A gap's detail is its
  estimate; a known skill says "known" or "skipped", a removed one "left
  out". Edges come from each requirement's `{:prerequisite_of, key}`
  reasons (a skipped step keeps its requirement's reasons) and from what
  each removed skill was needed by.

  ## Examples

      iex> {nodes, edges} =
      ...>   UformWeb.SkillGraph.from_gaps(%{
      ...>     for_goal: [],
      ...>     needed_first: [],
      ...>     met: [],
      ...>     skipped: [],
      ...>     removed: [%{key: "sql", needed_by: ["ecto"]}],
      ...>     steps: %{},
      ...>     names: %{"sql" => "SQL"}
      ...>   })
      iex> {nodes, edges}
      {[%{key: "sql", label: "SQL", detail: "left out", tone: :excluded}], [{"sql", "ecto"}]}
  """
  @spec from_gaps(gaps()) :: {[GraphLayout.node_in()], [GraphLayout.edge_in()]}
  def from_gaps(%{
        for_goal: for_goal,
        needed_first: needed_first,
        met: met,
        skipped: skipped,
        removed: removed,
        steps: steps,
        names: names
      }) do
    nodes =
      Enum.map(for_goal, &graph_node(&1.key, :goal, estimate(steps, &1.key), names)) ++
        Enum.map(needed_first, &graph_node(&1.key, :gap, estimate(steps, &1.key), names)) ++
        Enum.map(met, &graph_node(&1.key, :known, "known", names)) ++
        Enum.map(skipped, &graph_node(&1.key, :known, "skipped", names)) ++
        Enum.map(removed, &graph_node(&1.key, :excluded, "left out", names))

    prerequisites =
      for %{key: key, reasons: reasons} <- for_goal ++ needed_first ++ met ++ skipped,
          {:prerequisite_of, dependent} <- reasons,
          do: {key, dependent}

    assumed =
      for %{key: key, needed_by: needed_by} <- removed,
          dependent <- needed_by || [],
          do: {key, dependent}

    {nodes, prerequisites ++ assumed}
  end

  defp graph_node(key, tone, detail, names),
    do: %{key: key, label: PlanText.skill_name(names, key), detail: detail, tone: tone}

  defp estimate(steps, key), do: Format.duration(Map.fetch!(steps, key).minutes)
end
