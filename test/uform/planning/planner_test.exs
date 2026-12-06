defmodule Uform.Planning.PlannerTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Generators
  alias Uform.Planning.{GapAnalysis, Plan, Planner, Step, Target}
  alias Uform.Skills.{Affinity, Graph, Prerequisite, Skill}

  defp skill(key, opts \\ []),
    do: %Skill{key: key, name: opts[:name] || String.upcase(key), complexity: opts[:c] || 1.0}

  defp prereq(skill, requires, min \\ 1),
    do: %Prerequisite{skill: skill, requires: requires, min_level: min}

  defp target(key, level \\ 1, importance \\ :core),
    do: %Target{key: key, level: level, importance: importance}

  defp plan(graph, levels, targets) do
    analysis = GapAnalysis.analyze(graph, levels, targets, MapSet.new())
    Planner.plan(analysis, graph, levels, 2)
  end

  defp estimate_fields(%Step{} = s),
    do:
      {s.key, s.from, s.to, s.minutes, s.base_minutes, s.discount, s.transfer_from, s.importance}

  test "orders prerequisites first" do
    graph =
      Graph.from_parts(
        [skill("a"), skill("b"), skill("c")],
        [prereq("a", "b"), prereq("b", "c")],
        []
      )

    assert {:ok, %Plan{steps: steps}} = plan(graph, %{}, [target("a")])
    assert Enum.map(steps, & &1.key) == ["c", "b", "a"]
    assert Enum.map(steps, & &1.position) == [1, 2, 3]

    assert [%Step{requires: ["b"], status: :pending, from: 0, to: 1}] =
             Enum.filter(steps, &(&1.key == "a"))
  end

  test "breaks ties by importance, then minutes, then name" do
    graph =
      Graph.from_parts(
        [
          skill("rec", c: 0.5),
          skill("big", c: 1.5),
          skill("small", c: 0.5),
          skill("alpha", c: 0.5)
        ],
        [],
        []
      )

    targets = [
      target("rec", 1, :recommended),
      target("big"),
      target("small"),
      target("alpha")
    ]

    assert {:ok, %Plan{steps: steps}} = plan(graph, %{}, targets)
    assert Enum.map(steps, & &1.key) == ["alpha", "small", "big", "rec"]
  end

  test "skips tiny steps and treats them as satisfied" do
    graph =
      Graph.from_parts([skill("a"), skill("tiny", c: 0.1)], [prereq("a", "tiny")], [])

    assert {:ok, plan} = plan(graph, %{}, [target("a")])
    assert [%Step{key: "a", requires: [], position: 1}] = plan.steps
    assert [%Step{key: "tiny", status: :skipped, position: nil}] = plan.skipped
    assert plan.total_minutes == hd(plan.steps).minutes
  end

  test "a step waits for what a skipped prerequisite of it needs" do
    # a needs p, which is skipped (12 min), and p needs q: q comes before a
    # even though a is shorter.
    graph =
      Graph.from_parts(
        [skill("a"), skill("p", c: 0.1), skill("q")],
        [prereq("a", "p"), prereq("p", "q", 2)],
        []
      )

    assert {:ok, plan} = plan(graph, %{}, [target("a")])
    assert Enum.map(plan.steps, & &1.key) == ["q", "a"]
    assert [%Step{key: "p", status: :skipped}] = plan.skipped
    assert [%Step{requires: []}] = Enum.filter(plan.steps, &(&1.key == "a"))
  end

  test "steps and skipped steps keep the estimate's baseline and factors" do
    graph =
      Graph.from_parts(
        [skill("a"), skill("tiny", c: 0.1), skill("src")],
        [prereq("a", "tiny")],
        [%Affinity{from: "src", to: "a", factor: 0.4, note: "src helps a"}]
      )

    levels = %{"src" => 4}
    analysis = GapAnalysis.analyze(graph, levels, [target("a", 2)], MapSet.new())

    assert {:ok, %Plan{steps: [a], skipped: [tiny]}} = Planner.plan(analysis, graph, levels, 6)

    # 0->2 is 10 h; 600 x (1 - 0.4) x 0.9 = 324
    assert %Step{base_minutes: 600, minutes: 324, transfer_from: "src"} = a
    assert_in_delta a.discount, 0.4, 1.0e-9
    assert_in_delta a.experience_factor, 0.9, 1.0e-9

    # 0->1 is 2 h x 0.1 complexity = 12 base minutes, skipped below 30
    assert %Step{base_minutes: 12, minutes: 11, discount: +0.0, status: :skipped} = tiny
    assert_in_delta tiny.experience_factor, 0.9, 1.0e-9
  end

  test "a step's transfer counts the level an earlier step raises its source to" do
    # Ecto needs SQL 2, so the SQL 1->2 step comes first and Ecto is learned
    # knowing SQL at 2, not at the 1 the learner starts from.
    graph =
      Graph.from_parts(
        [skill("sql"), skill("ecto")],
        [prereq("ecto", "sql", 2)],
        [%Affinity{from: "sql", to: "ecto", factor: 0.4, note: "sql helps ecto"}]
      )

    assert {:ok, %Plan{steps: [sql, ecto]}} = plan(graph, %{"sql" => 1}, [target("ecto", 2)])
    assert %Step{key: "sql", from: 1, to: 2} = sql

    # 0->2 is 10 h; 600 x (1 - 0.4 x 2/4) = 480
    assert %Step{key: "ecto", minutes: 480, base_minutes: 600, transfer_from: "sql"} = ecto
    assert_in_delta ecto.discount, 0.2, 1.0e-9
  end

  test "a step an earlier step brings under the threshold is skipped" do
    # 0->1 is 2 h x 0.5 = 60 min, kept from levels where src is 0; src at 4
    # takes 0.8 off, capped at 0.6, and the plan's own src 0->4 step gets it there.
    graph =
      Graph.from_parts(
        [skill("src"), skill("small", c: 0.5)],
        [prereq("small", "src", 4)],
        [%Affinity{from: "src", to: "small", factor: 0.8, note: "src helps small"}]
      )

    assert {:ok, %Plan{steps: [src], skipped: [small]}} =
             plan(graph, %{}, [target("small", 1)])

    assert %Step{key: "src", requires: []} = src
    # 60 x (1 - 0.6) = 24, under 30
    assert %Step{key: "small", minutes: 24, status: :skipped, position: nil} = small
  end

  test "goal already met gives an empty plan" do
    graph = Graph.from_parts([skill("a")], [], [])

    assert {:ok, %Plan{steps: [], skipped: [], total_minutes: 0}} =
             plan(graph, %{"a" => 2}, [target("a", 2)])
  end

  test "falls back to the key when the skill is unknown" do
    graph = Graph.from_parts([], [], [])
    assert {:ok, %Plan{steps: [%Step{name: "ghost"}]}} = plan(graph, %{}, [target("ghost")])
  end

  test "name decides ties when importance and minutes are equal" do
    graph = Graph.from_parts([skill("a", name: "Zed"), skill("z", name: "Abe")], [], [])

    assert {:ok, %Plan{steps: steps}} = plan(graph, %{}, [target("a"), target("z")])
    assert Enum.map(steps, & &1.key) == ["z", "a"]
  end

  test "the key breaks ties when importance, minutes and name are equal" do
    # Custom skills can share a name. 40 keys go past the 32 where maps stop
    # iterating in key order, so only an explicit tie-break keeps this stable.
    keys = for i <- 1..40, do: "k" <> String.pad_leading(Integer.to_string(i), 2, "0")
    graph = Graph.from_parts(Enum.map(keys, &skill(&1, name: "Same")), [], [])

    assert {:ok, %Plan{steps: steps}} =
             plan(graph, %{}, keys |> Enum.reverse() |> Enum.map(&target/1))

    assert Enum.map(steps, & &1.key) == keys
  end

  test "re-sorts the ready set after every pick" do
    graph =
      Graph.from_parts([skill("a"), skill("b"), skill("r")], [prereq("b", "a")], [])

    targets = [target("b"), target("r", 1, :recommended)]

    assert {:ok, %Plan{steps: steps}} = plan(graph, %{}, targets)
    assert Enum.map(steps, & &1.key) == ["a", "b", "r"]
  end

  test "returns {:error, {:cycle, keys}} for cyclic data" do
    graph =
      Graph.from_parts(
        [skill("a"), skill("b"), skill("c")],
        [prereq("a", "b"), prereq("b", "a")],
        []
      )

    assert {:error, {:cycle, keys}} = plan(graph, %{}, [target("a"), target("c")])
    assert keys == ["a", "b"]
  end

  property "every step's requires appear at an earlier position" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      {:ok, plan} = plan(graph, levels, targets)
      positions = Map.new(plan.steps, &{&1.key, &1.position})

      for step <- plan.steps, req <- step.requires do
        assert positions[req] < step.position
      end

      assert Enum.map(plan.steps, & &1.position) == Enum.to_list(1..length(plan.steps)//1)
    end
  end

  property "requires equals the graph prerequisites restricted to non-skipped steps" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      {:ok, plan} = plan(graph, levels, targets)
      step_keys = MapSet.new(plan.steps, & &1.key)

      for step <- plan.steps do
        expected =
          graph
          |> Graph.requires(step.key)
          |> Enum.map(&elem(&1, 0))
          |> Enum.filter(&(&1 in step_keys))

        assert Enum.sort(step.requires) == Enum.sort(Enum.uniq(expected))
      end
    end
  end

  property "no key appears twice across steps and skipped" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      {:ok, plan} = plan(graph, levels, targets)
      keys = Enum.map(plan.steps ++ plan.skipped, & &1.key)
      assert keys == Enum.uniq(keys)
    end
  end

  property "every step has from < to" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      {:ok, plan} = plan(graph, levels, targets)
      assert Enum.all?(plan.steps ++ plan.skipped, &(&1.from < &1.to))
    end
  end

  property "total_minutes equals the sum of the steps" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      {:ok, plan} = plan(graph, levels, targets)
      assert plan.total_minutes == plan.steps |> Enum.map(& &1.minutes) |> Enum.sum()
    end
  end

  property "finishing the first step and planning again leaves the rest of the plan as it was" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 100) do
      {:ok, plan} = plan(graph, levels, targets)

      with [first | rest] <- plan.steps do
        raised = Map.update(levels, first.key, first.to, &max(&1, first.to))
        {:ok, again} = plan(graph, raised, targets)

        assert Enum.map(again.steps, &estimate_fields/1) == Enum.map(rest, &estimate_fields/1)
      end
    end
  end

  property "steps and skipped together cover exactly the gap keys" do
    check all({graph, levels, targets} <- Generators.dag_scenario(), max_runs: 50) do
      analysis = GapAnalysis.analyze(graph, levels, targets, MapSet.new())
      {:ok, plan} = Planner.plan(analysis, graph, levels, 2)

      assert Enum.sort(Enum.map(plan.steps ++ plan.skipped, & &1.key)) ==
               Enum.sort(Enum.map(analysis.gaps, & &1.key))
    end
  end
end
