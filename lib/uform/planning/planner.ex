defmodule Uform.Planning.Planner do
  @moduledoc """
  Turns a gap analysis into an ordered path. Pure; no IO.

  Ordering is Kahn's algorithm over the prerequisite edges between gap steps.
  After every pick the ready steps are sorted again: core before
  recommended, then fewer minutes, then name, then key (custom skills can
  share a name), so the order is fully deterministic.

  Estimates are made as of each pick: a step is estimated with the levels
  the learner starts from, raised to the targets of the steps placed before
  it. Ecto after a SQL 1->2 step therefore gets the transfer from SQL at 2,
  the level the learner will have by then. Finishing the path's first step
  and planning again from the raised levels leaves the rest of the plan as
  it was, so a done step never changes the estimates of the steps after it.
  """

  alias Uform.Planning.{Estimator, GapAnalysis, Plan, Requirement, Step}
  alias Uform.Skills.Graph

  @doc """
  Plans the gaps of `analysis`. A gap whose estimate says skip, from the
  start or once an earlier step raises its transfer source, is satisfied by
  assumption and listed in `skipped` (by key); a step that needs it waits
  only for what it needs in turn. Returns
  `{:error, {:cycle, keys}}` with the sorted keys that could not be ordered
  when prerequisites form a cycle (those keys include any steps waiting on
  the cycle).
  """
  @spec plan(GapAnalysis.t(), Graph.t(), %{String.t() => 0..4}, number() | nil) ::
          {:ok, Plan.t()} | {:error, {:cycle, [String.t()]}}
  def plan(%GapAnalysis{gaps: gaps}, %Graph{} = graph, levels, experience_years) do
    pending = Map.new(gaps, &{&1.key, &1})

    case order(pending, levels, %{graph: graph, years: experience_years}, [], []) do
      {:ok, ordered, skipped} ->
        keys = MapSet.new(ordered, & &1.key)

        steps =
          ordered
          |> Enum.with_index(1)
          |> Enum.map(fn {s, i} ->
            %{s | position: i, requires: Enum.filter(s.requires, &(&1 in keys))}
          end)

        {:ok,
         %Plan{
           steps: steps,
           skipped: Enum.sort_by(skipped, & &1.key),
           total_minutes: Step.pending_minutes(steps)
         }}

      {:error, stuck} ->
        {:error, {:cycle, stuck}}
    end
  end

  # Kahn's algorithm, estimating as it goes: every pending gap is estimated
  # with the levels the steps placed so far reach, and one under the skip
  # threshold leaves the plan. Then the best ready step is placed, and its
  # target raises the levels. If steps remain but none is ready, they are
  # stuck behind a cycle.
  defp order(pending, _levels, _context, acc, skipped) when map_size(pending) == 0,
    do: {:ok, Enum.reverse(acc), skipped}

  defp order(pending, levels, context, acc, skipped) do
    {skip, kept} =
      pending
      |> Map.values()
      |> Enum.map(fn req ->
        estimate = Estimator.estimate(req, context.graph, levels, context.years)
        build_step(req, estimate, context.graph)
      end)
      |> Enum.split_with(fn {_step, estimate} -> estimate.skip? end)

    pending = Map.drop(pending, Enum.map(skip, fn {step, _} -> step.key end))

    skipped =
      Enum.map(skip, fn {step, _} -> %{step | status: :skipped, requires: []} end) ++ skipped

    skipped_keys = MapSet.new(skipped, & &1.key)

    ready =
      for {step, _} <- kept,
          not Enum.any?(step.requires, &blocked?(&1, pending, skipped_keys, context.graph)),
          do: step

    case Enum.min_by(ready, &sort_key/1, fn -> nil end) do
      nil when map_size(pending) == 0 ->
        {:ok, Enum.reverse(acc), skipped}

      nil ->
        {:error, pending |> Map.keys() |> Enum.sort()}

      step ->
        levels = Map.update(levels, step.key, step.to, &max(&1, step.to))
        order(Map.delete(pending, step.key), levels, context, [step | acc], skipped)
    end
  end

  # Whether a requirement still holds a step back: it is pending, or it is
  # skipped (satisfied by assumption) but something it needs is pending.
  defp blocked?(key, pending, skipped, graph, seen \\ MapSet.new())

  defp blocked?(key, pending, _skipped, _graph, _seen) when is_map_key(pending, key), do: true

  defp blocked?(key, pending, skipped, graph, seen) do
    key in skipped and key not in seen and
      graph
      |> Graph.requires(key)
      |> Enum.any?(fn {req, _min} ->
        blocked?(req, pending, skipped, graph, MapSet.put(seen, key))
      end)
  end

  defp build_step(%Requirement{} = req, estimate, graph) do
    name =
      case Graph.skill(graph, req.key) do
        {:ok, skill} -> skill.name
        :error -> req.key
      end

    step = %Step{
      key: req.key,
      name: name,
      from: req.current,
      to: req.target,
      minutes: estimate.minutes,
      base_minutes: estimate.base_minutes,
      discount: estimate.discount,
      transfer_from: estimate.transfer_from,
      transfer_note: estimate.transfer_note,
      experience_factor: estimate.experience_factor,
      importance: req.importance,
      reasons: req.reasons,
      requires: graph |> Graph.requires(req.key) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    }

    {step, estimate}
  end

  # A total order: the key settles ties between skills that share a name.
  defp sort_key(step), do: {importance_rank(step.importance), step.minutes, step.name, step.key}

  defp importance_rank(:core), do: 0
  defp importance_rank(:recommended), do: 1
end
