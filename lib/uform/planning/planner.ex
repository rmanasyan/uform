defmodule Uform.Planning.Planner do
  @moduledoc """
  Turns a gap analysis into an ordered path. Pure; no IO.

  Ordering is Kahn's algorithm over the prerequisite edges between gap steps.
  After every pick the ready steps are sorted again: core before
  recommended, then fewer minutes, then name, then key (custom skills can
  share a name), so the order is fully deterministic.
  """

  alias Uform.Planning.{Estimator, GapAnalysis, Plan, Requirement, Step}
  alias Uform.Skills.Graph

  @doc """
  Plans the gaps of `analysis`. Gaps whose estimate says skip are satisfied by
  assumption and listed in `skipped`. Returns `{:error, {:cycle, keys}}` with
  the sorted keys that could not be ordered when prerequisites form a cycle
  (those keys include any steps waiting on the cycle).
  """
  @spec plan(GapAnalysis.t(), Graph.t(), %{String.t() => 0..4}, number()) ::
          {:ok, Plan.t()} | {:error, {:cycle, [String.t()]}}
  def plan(%GapAnalysis{gaps: gaps}, %Graph{} = graph, levels, experience_years) do
    {skipped, kept} =
      gaps
      |> Enum.map(&build_step(&1, Estimator.estimate(&1, graph, levels, experience_years), graph))
      |> Enum.split_with(fn {_step, estimate} -> estimate.skip? end)

    steps = for {step, _} <- kept, do: step
    keys = MapSet.new(steps, & &1.key)
    steps = Enum.map(steps, &%{&1 | requires: Enum.filter(&1.requires, fn k -> k in keys end)})

    case order(Map.new(steps, &{&1.key, &1}), MapSet.new(), []) do
      {:ok, ordered} ->
        ordered = ordered |> Enum.with_index(1) |> Enum.map(fn {s, i} -> %{s | position: i} end)

        skipped =
          for {step, _} <- skipped, do: %{step | status: :skipped, requires: []}

        {:ok,
         %Plan{
           steps: ordered,
           skipped: skipped,
           total_minutes: Step.pending_minutes(ordered)
         }}

      {:error, stuck} ->
        {:error, {:cycle, stuck}}
    end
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

  # Kahn's algorithm: repeatedly take the best step whose requirements are all
  # placed. If steps remain but none is ready, they are stuck behind a cycle.
  defp order(pending, _done, acc) when map_size(pending) == 0, do: {:ok, Enum.reverse(acc)}

  defp order(pending, done, acc) do
    ready = pending |> Map.values() |> Enum.filter(&Enum.all?(&1.requires, fn k -> k in done end))

    case Enum.min_by(ready, &sort_key/1, fn -> nil end) do
      nil -> {:error, pending |> Map.keys() |> Enum.sort()}
      step -> order(Map.delete(pending, step.key), MapSet.put(done, step.key), [step | acc])
    end
  end

  # A total order: the key settles ties between skills that share a name.
  defp sort_key(step), do: {importance_rank(step.importance), step.minutes, step.name, step.key}

  defp importance_rank(:core), do: 0
  defp importance_rank(:recommended), do: 1
end
