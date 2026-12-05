defmodule Uform.Planning.ReplannerTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Planning.{Diff, Plan, Replanner, Step}

  defp step(key, minutes \\ 60, opts \\ []) do
    %Step{
      key: key,
      name: key,
      from: 0,
      to: 1,
      minutes: minutes,
      importance: :core,
      status: opts[:status] || :pending
    }
  end

  defp steps(keys), do: Enum.map(keys, &step/1)

  test "identical plans give an empty diff" do
    old = steps(~w(a b c))
    d = Replanner.diff(old, old, ~D[2026-12-20], ~D[2026-12-20])

    assert d == %Diff{added: [], removed: [], moved: [], delta_minutes: 0, delta_finish_days: 0}
  end

  test "detects added and removed" do
    d = Replanner.diff(steps(~w(a b c)), [step("a"), step("d", 100), step("e", 30)], nil, nil)

    assert d.added == ["d", "e"]
    assert d.removed == ["b", "c"]
    assert d.moved == []
    assert d.delta_minutes == 130 - 120
    assert d.delta_finish_days == nil
  end

  test "delta_minutes counts pending steps only" do
    old = [step("a", 50, status: :done), step("b", 40)]
    new = [step("b", 70)]
    assert Replanner.diff(old, new, nil, nil).delta_minutes == 30
  end

  test "delta_finish_days is new minus old" do
    d = Replanner.diff([], [], ~D[2026-12-20], ~D[2026-12-15])
    assert d.delta_finish_days == -5
    assert Replanner.diff([], [], nil, ~D[2026-12-15]).delta_finish_days == nil
  end

  test "one moved step is reported alone" do
    d = Replanner.diff(steps(~w(a b c)), steps(~w(b c a)), nil, nil)
    assert d.moved == ["a"]
    assert d.added == [] and d.removed == []
  end

  test "added and removed steps do not count as moves" do
    d = Replanner.diff(steps(~w(a x b c)), steps(~w(a b y c)), nil, nil)
    assert d.moved == []
    assert d.added == ["y"]
    assert d.removed == ["x"]
  end

  test "rebase keeps done steps first and renumbers" do
    done = [step("c", 30, status: :done), step("a", 20, status: :done)]
    plan = %Plan{steps: steps(~w(a b c d)), skipped: [], total_minutes: 240}

    rebased = Replanner.rebase(done, plan)

    assert Enum.map(rebased.steps, & &1.key) == ~w(c a b d)
    assert Enum.map(rebased.steps, & &1.position) == [1, 2, 3, 4]
    assert Enum.map(rebased.steps, & &1.status) == [:done, :done, :pending, :pending]
    assert rebased.total_minutes == 120
  end

  property "diffing a plan against itself is empty" do
    check all(
            keys <-
              StreamData.uniq_list_of(StreamData.string(?a..?z, min_length: 1), max_length: 12)
          ) do
      plan = steps(keys)

      assert %Diff{added: [], removed: [], moved: [], delta_minutes: 0} =
               Replanner.diff(plan, plan, nil, nil)
    end
  end

  property "moved steps are common to both plans" do
    check all(
            keys <- StreamData.uniq_list_of(StreamData.integer(1..30), max_length: 12),
            shuffled <- StreamData.map(StreamData.constant(keys), &Enum.shuffle/1)
          ) do
      d =
        Replanner.diff(
          steps(Enum.map(keys, &"k#{&1}")),
          steps(Enum.map(shuffled, &"k#{&1}")),
          nil,
          nil
        )

      assert d.added == [] and d.removed == []
      assert Enum.all?(d.moved, &(&1 in Enum.map(keys, fn k -> "k#{k}" end)))
      # the unmoved remainder keeps its relative order, so at most n-1 move for n > 0
      assert length(d.moved) <= max(length(keys) - 1, 0)
    end
  end
end
