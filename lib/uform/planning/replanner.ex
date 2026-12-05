defmodule Uform.Planning.Replanner do
  @moduledoc """
  Explains a path change: which steps were added, removed or truly moved, and
  what that did to total minutes and the finish date. Also rebases a fresh
  plan onto the steps the learner has already completed.
  """

  alias Uform.Planning.{Diff, Plan, Step}

  @doc """
  Diffs `old` against `new`, telling steps apart by `Step.id/1` (`{key, to}`).

  Raising a goal (Elixir 3→4 next to a done Elixir 0→3) is therefore an
  added step, while a step whose starting level or estimate changed is the
  same step. Ids are assumed unique within each list, as `Planner.plan/4`
  and `rebase/2` produce them.

  `added` (in new order) and `removed` (in old order) are ids in only one
  list. An id counts as `moved` when it is in both lists but not part of a
  longest increasing subsequence of the new positions taken in old order;
  `moved` is in new order. `delta_minutes` compares pending minutes;
  `delta_finish_days` is `nil` unless both finish dates are known.
  """
  @spec diff([Step.t()], [Step.t()], Date.t() | nil, Date.t() | nil) :: Diff.t()
  def diff(old, new, old_finish, new_finish) do
    old_ids = Enum.map(old, &Step.id/1)
    new_ids = Enum.map(new, &Step.id/1)
    old_set = MapSet.new(old_ids)
    new_set = MapSet.new(new_ids)

    new_index = new_ids |> Enum.with_index() |> Map.new()
    common_in_old_order = Enum.filter(old_ids, &MapSet.member?(new_set, &1))
    stable = common_in_old_order |> lis_by(&Map.fetch!(new_index, &1)) |> MapSet.new()

    %Diff{
      added: Enum.reject(new_ids, &MapSet.member?(old_set, &1)),
      removed: Enum.reject(old_ids, &MapSet.member?(new_set, &1)),
      moved:
        Enum.filter(new_ids, &(MapSet.member?(old_set, &1) and not MapSet.member?(stable, &1))),
      delta_minutes: pending_minutes(new) - pending_minutes(old),
      delta_finish_days: finish_delta(old_finish, new_finish)
    }
  end

  @doc """
  Puts the `done` steps (in their given order) before the plan's remaining
  steps and renumbers every position from 1. `total_minutes` counts the
  pending steps only.

  A plan step is dropped only when a done step already covers it: same key,
  and the highest done target for that key is at or above the step's
  target. A step that raises a done skill further (Elixir 3→4 after a done
  Elixir 0→3) stays. `plan` is expected to come from levels that already
  include the done steps, so the steps it keeps start where those ended.
  """
  @spec rebase([Step.t()], Plan.t()) :: Plan.t()
  def rebase(done, %Plan{} = plan) do
    done_to =
      Enum.reduce(done, %{}, fn %Step{key: key, to: to}, acc ->
        Map.update(acc, key, to, &max(&1, to))
      end)

    rest = Enum.reject(plan.steps, &(Map.get(done_to, &1.key, 0) >= &1.to))

    steps =
      (done ++ rest)
      |> Enum.with_index(1)
      |> Enum.map(fn {step, i} -> %{step | position: i} end)

    %{plan | steps: steps, total_minutes: pending_minutes(steps)}
  end

  defp pending_minutes(steps),
    do: for(%Step{status: :pending, minutes: m} <- steps, reduce: 0, do: (acc -> acc + m))

  defp finish_delta(nil, _), do: nil
  defp finish_delta(_, nil), do: nil
  defp finish_delta(old, new), do: Date.diff(new, old)

  # Longest increasing subsequence (O(n^2) DP) of `items` ordered by `rank`.
  # Keys in it keep their relative order across both plans, so they are the
  # largest set that did not move; everything else common to both lists had
  # to jump over them. Moving one step out of n therefore reports one move,
  # not the n-1 steps it passed.
  defp lis_by([], _rank), do: []

  defp lis_by(items, rank) do
    ranked = Enum.map(items, &{&1, rank.(&1)})

    # Each entry is the best increasing chain ending at that item, reversed.
    chains =
      Enum.reduce(ranked, [], fn {_item, r} = entry, done ->
        best =
          done
          |> Enum.filter(fn [{_, prev} | _] -> prev < r end)
          |> Enum.max_by(&length/1, fn -> [] end)

        done ++ [[entry | best]]
      end)

    chains
    |> Enum.max_by(&length/1)
    |> Enum.reverse()
    |> Enum.map(&elem(&1, 0))
  end
end
