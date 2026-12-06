defmodule UformWeb.SkillGraph do
  @moduledoc """
  Turns what the Gaps screen knows about a goal into the nodes and edges
  `UformWeb.GraphLayout` places. Pure: plain maps in, plain lists out.

  Each skill gets a tone: `:goal` for the goal's own gaps, `:gap` for the
  gaps they build on, `:known` for skills already met or covered (skipped by
  the planner), and `:excluded` for skills the learner removed. An edge runs
  from a prerequisite to the skill that builds on it. The details use the
  list view's words: "known", "covered", "removed".
  """

  alias UformWeb.{Format, GraphLayout, PlanText}

  @type gaps :: %{
          required(:for_goal) => [Uform.Planning.Requirement.t()],
          required(:needed_first) => [Uform.Planning.Requirement.t()],
          required(:met) => [Uform.Planning.Requirement.t()],
          required(:skipped) => [Uform.Planning.Step.t()],
          required(:removed) => [%{key: String.t(), needed_by: [String.t()] | nil}],
          required(:requires) => %{String.t() => [String.t()]},
          required(:steps) => %{String.t() => Uform.Planning.Step.t()},
          required(:names) => %{String.t() => String.t()},
          optional(atom()) => any()
        }

  @doc """
  The nodes and edges for the Gaps screen's assigns. A gap's detail is its
  estimate; a known skill says "known" or "covered", a removed one
  "removed". Edges come from each requirement's `{:prerequisite_of, key}`
  reasons (a skipped step keeps its requirement's reasons), from what each
  removed skill was needed by, and from `requires` (each removed skill's
  prerequisite keys) to the removed skill, for prerequisites in the graph,
  so a removed skill sits right of what it builds on.

  ## Examples

      iex> {nodes, edges} =
      ...>   UformWeb.SkillGraph.from_gaps(%{
      ...>     for_goal: [],
      ...>     needed_first: [],
      ...>     met: [],
      ...>     skipped: [],
      ...>     removed: [%{key: "sql", needed_by: ["ecto"]}],
      ...>     requires: %{"sql" => []},
      ...>     steps: %{},
      ...>     names: %{"sql" => "SQL"}
      ...>   })
      iex> {nodes, edges}
      {[%{key: "sql", label: "SQL", detail: "removed", tone: :excluded}], [{"sql", "ecto"}]}
  """
  @spec from_gaps(gaps()) :: {[GraphLayout.node_in()], [GraphLayout.edge_in()]}
  def from_gaps(%{
        for_goal: for_goal,
        needed_first: needed_first,
        met: met,
        skipped: skipped,
        removed: removed,
        requires: requires,
        steps: steps,
        names: names
      }) do
    nodes =
      Enum.map(for_goal, &graph_node(&1.key, :goal, estimate(steps, &1.key), names)) ++
        Enum.map(needed_first, &graph_node(&1.key, :gap, estimate(steps, &1.key), names)) ++
        Enum.map(met, &graph_node(&1.key, :known, "known", names)) ++
        Enum.map(skipped, &graph_node(&1.key, :known, "covered", names)) ++
        Enum.map(removed, &graph_node(&1.key, :excluded, "removed", names))

    prerequisites =
      for %{key: key, reasons: reasons} <- for_goal ++ needed_first ++ met ++ skipped,
          {:prerequisite_of, dependent} <- reasons,
          do: {key, dependent}

    assumed =
      for %{key: key, needed_by: needed_by} <- removed,
          dependent <- needed_by || [],
          do: {key, dependent}

    keys = MapSet.new(nodes, & &1.key)

    builds_on =
      for %{key: key} <- removed,
          prerequisite <- Map.get(requires, key, []),
          prerequisite in keys,
          do: {prerequisite, key}

    {nodes, prerequisites ++ assumed ++ builds_on}
  end

  defp graph_node(key, tone, detail, names),
    do: %{key: key, label: PlanText.skill_name(names, key), detail: detail, tone: tone}

  defp estimate(steps, key), do: Format.duration(Map.fetch!(steps, key).minutes)
end
