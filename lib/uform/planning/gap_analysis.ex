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

    {required, assumed} = propagate(seeds, graph, levels, excluded)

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

  # Worklist over {key, level, importance, reason}. A key is expanded again only
  # when its level or importance rises, so prerequisite cycles terminate.
  # Order of the queue does not affect the result.
  defp propagate(queue, graph, levels, excluded) do
    ctx = %{graph: graph, levels: levels, excluded: excluded}
    visit(queue, ctx, %{required: %{}, assumed: %{}})
  end

  defp visit([], _ctx, state), do: {state.required, state.assumed}

  defp visit([{key, level, importance, reason} | queue], ctx, state) do
    {entry, changed?} = merge(Map.fetch(state.required, key), level, importance, reason)
    state = put_in(state.required[key], entry)
    {new_level, new_importance, _reasons} = entry
    met? = Map.get(ctx.levels, key, 0) >= new_level

    if changed? and not met? do
      {work, assumed} = expand(ctx, key, new_importance, state.assumed)
      visit(work ++ queue, ctx, %{state | assumed: assumed})
    else
      visit(queue, ctx, state)
    end
  end

  # Merges a new demand into the existing requirement entry (or creates it).
  # Returns the entry and whether its level or importance changed (or it is new).
  defp merge(:error, level, importance, reason), do: {{level, importance, [reason]}, true}

  defp merge({:ok, {old_level, old_importance, reasons}}, level, importance, reason) do
    new_level = max(old_level, level)
    new_importance = if :core in [old_importance, importance], do: :core, else: :recommended
    new_reasons = if reason in reasons, do: reasons, else: [reason | reasons]

    {{new_level, new_importance, new_reasons},
     {new_level, new_importance} != {old_level, old_importance}}
  end

  # Turns a key's prerequisites into new work items, or `assumed` entries when excluded.
  defp expand(ctx, key, importance, assumed) do
    ctx.graph
    |> Graph.requires(key)
    |> Enum.reduce({[], assumed}, fn {req_key, min_level}, {work, assumed} ->
      if MapSet.member?(ctx.excluded, req_key) do
        {work, Map.update(assumed, req_key, MapSet.new([key]), &MapSet.put(&1, key))}
      else
        {[{req_key, min_level, importance, {:prerequisite_of, key}} | work], assumed}
      end
    end)
  end
end
