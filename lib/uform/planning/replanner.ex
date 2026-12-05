defmodule Uform.Planning.Replanner do
  @moduledoc """
  Explains a path change: which steps were added, removed or truly moved, and
  what that did to total minutes and the finish date. Also rebases a fresh
  plan onto the steps the learner has already completed.
  """

  alias Uform.Planning.{Diff, Plan, Step}

  @doc """
  Diffs `old` against `new`.

  `added` and `removed` are keys in only one list. A key counts as `moved`
  when it is in both lists but not part of a longest increasing subsequence
  of the new positions taken in old order. `delta_minutes` compares pending
  minutes; `delta_finish_days` is `nil` unless both finish dates are known.
  """
  @spec diff([Step.t()], [Step.t()], Date.t() | nil, Date.t() | nil) :: Diff.t()
  def diff(old, new, old_finish, new_finish) do
    old_keys = Enum.map(old, & &1.key)
    new_keys = Enum.map(new, & &1.key)
    old_set = MapSet.new(old_keys)
    new_set = MapSet.new(new_keys)

    new_index = new_keys |> Enum.with_index() |> Map.new()
    common_in_old_order = Enum.filter(old_keys, &MapSet.member?(new_set, &1))
    stable = common_in_old_order |> lis_by(&Map.fetch!(new_index, &1)) |> MapSet.new()

    %Diff{
      added: Enum.reject(new_keys, &MapSet.member?(old_set, &1)),
      removed: Enum.reject(old_keys, &MapSet.member?(new_set, &1)),
      moved:
        Enum.filter(new_keys, &(MapSet.member?(old_set, &1) and not MapSet.member?(stable, &1))),
      delta_minutes: pending_minutes(new) - pending_minutes(old),
      delta_finish_days: finish_delta(old_finish, new_finish)
    }
  end

  @doc """
  Puts the `done` steps (in their given order) before the plan's remaining
  steps, drops the done keys from the plan, and renumbers every step's
  position from 1. `total_minutes` counts pending steps only.
  """
  @spec rebase([Step.t()], Plan.t()) :: Plan.t()
  def rebase(done, %Plan{} = plan) do
    done_keys = MapSet.new(done, & &1.key)
    rest = Enum.reject(plan.steps, &MapSet.member?(done_keys, &1.key))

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
