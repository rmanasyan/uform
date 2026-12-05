defmodule Uform.Planning.GapAnalysis do
  @moduledoc """
  Finds what a learner is missing for a goal: the targets plus their transitive
  prerequisites, compared with current levels. Pure; no IO.
  """

  alias Uform.Planning.{Requirement, Target}
  alias Uform.Skills.Graph

  defstruct gaps: [], met: [], assumed: []

  @type key :: String.t()
  @type t :: %__MODULE__{
          gaps: [Requirement.t()],
          met: [Requirement.t()],
          assumed: [%{key: key(), needed_by: [key()]}]
        }

  @doc """
  Analyzes `targets` against `levels`. Prerequisites are expanded only from
  requirements that are gaps (current < target): a skill the learner already
  has at the required level satisfies its own prerequisites, so it appears in
  `met` but pulls nothing in. Excluded skills are never required; when
  they are prerequisites they are reported in `assumed` instead.
  """
  @spec analyze(Graph.t(), %{key() => 0..4}, [Target.t()], MapSet.t(key())) :: t()
  def analyze(%Graph{} = graph, levels, targets, %MapSet{} = excluded) do
    seeds =
      for t <- targets,
          not MapSet.member?(excluded, t.key),
          do: {t.key, t.level, t.importance, :goal}

    {required, assumed} = propagate(seeds, graph, levels, excluded, %{}, %{})

    reqs =
      required
      |> Enum.map(fn {key, {level, importance, reasons}} ->
        %Requirement{
          key: key,
          current: Map.get(levels, key, 0),
          target: level,
          importance: importance,
          reasons: Enum.sort_by(reasons, &reason_order/1)
        }
      end)
      |> Enum.sort_by(& &1.key)

    {gaps, met} = Enum.split_with(reqs, &(&1.current < &1.target))

    %__MODULE__{
      gaps: gaps,
      met: met,
      assumed:
        assumed
        |> Enum.map(fn {key, by} -> %{key: key, needed_by: Enum.sort(MapSet.to_list(by))} end)
        |> Enum.sort_by(& &1.key)
    }
  end

  defp reason_order(:goal), do: {0, ""}
  defp reason_order({:prerequisite_of, key}), do: {1, key}

  # Worklist over {key, level, importance, reason}. A key is re-expanded only
  # when its level or importance rises, so cycles still terminate.
  defp propagate([], _graph, _levels, _excluded, required, assumed), do: {required, assumed}

  defp propagate(
         [{key, level, importance, reason} | rest],
         graph,
         levels,
         excluded,
         required,
         assumed
       ) do
    {old_level, old_imp, reasons} = Map.get(required, key, {0, :recommended, []})
    new_level = max(old_level, level)
    new_imp = if :core in [old_imp, importance], do: :core, else: :recommended
    new_reasons = if reason in reasons, do: reasons, else: [reason | reasons]
    required = Map.put(required, key, {new_level, new_imp, new_reasons})

    unchanged? = {new_level, new_imp} == {old_level, old_imp} and old_level > 0
    met? = Map.get(levels, key, 0) >= new_level

    if unchanged? or met? do
      propagate(rest, graph, levels, excluded, required, assumed)
    else
      {work, assumed} = expand(graph, key, new_imp, excluded, assumed)

      propagate(Enum.reverse(work) ++ rest, graph, levels, excluded, required, assumed)
    end
  end

  # Splits a key's prerequisites into new work items and excluded (assumed) ones.
  defp expand(graph, key, importance, excluded, assumed) do
    graph
    |> Graph.requires(key)
    |> Enum.reduce({[], assumed}, fn {req_key, min_level}, {work, assumed} ->
      if MapSet.member?(excluded, req_key) do
        {work, Map.update(assumed, req_key, MapSet.new([key]), &MapSet.put(&1, key))}
      else
        {[{req_key, min_level, importance, {:prerequisite_of, key}} | work], assumed}
      end
    end)
  end
end
