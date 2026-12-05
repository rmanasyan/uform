defmodule Uform.PlanningTest do
  use ExUnit.Case, async: true

  alias Uform.Demo.Personas
  alias Uform.Planning
  alias Uform.Planning.{GapAnalysis, Outcome, Planner, Scheduler, Target}
  alias Uform.Skills.{Catalog, Graph, Prerequisite, Skill}

  defp alex_input do
    alex = Personas.alex()
    catalog = Catalog.dev()
    {:ok, template} = Catalog.goal_template(catalog, alex.goal_template)

    %{
      graph: Graph.new(catalog),
      levels: alex.levels,
      experience_years: alex.experience_years,
      targets: template.targets,
      availability: alex.availability,
      from: ~D[2026-12-07]
    }
  end

  defp keys(steps), do: Enum.map(steps, & &1.key)

  test "build/1 runs gap analysis, planning and every pace in one call" do
    input = alex_input()

    assert {:ok, %Outcome{analysis: analysis, plan: plan, paces: paces}} = Planning.build(input)

    assert analysis == GapAnalysis.analyze(input.graph, input.levels, input.targets, MapSet.new())
    assert {:ok, plan} == Planner.plan(analysis, input.graph, input.levels, 6)
    assert paces == Scheduler.compare_paces(plan.steps, input.availability, input.from)
    assert %{sprint: {:ok, _}, steady: {:ok, _}, gentle: {:ok, _}} = paces
  end

  test "React experience lets Alex skip functional programming basics" do
    assert {:ok, %Outcome{plan: plan}} = Planning.build(alex_input())

    assert %{transfer_from: "reactjs"} =
             Enum.find(plan.skipped, &(&1.key == "functional-programming"))

    refute "functional-programming" in keys(plan.steps)
  end

  test "excluded skills are assumed instead of planned" do
    input = Map.put(alex_input(), :excluded, MapSet.new(["sql"]))

    assert {:ok, %Outcome{analysis: analysis, plan: plan}} = Planning.build(input)
    assert %{needed_by: ["ecto", "postgresql"]} = Enum.find(analysis.assumed, &(&1.key == "sql"))
    refute "sql" in keys(plan.steps)
  end

  test "custom skills merged with Graph.put_skills are planned after their prerequisites" do
    ash = %Skill{key: "ash", name: "Ash Framework", category: "elixir", origin: :user}

    graph =
      Graph.put_skills(
        Graph.new(Catalog.dev()),
        [ash],
        [
          %Prerequisite{skill: "ash", requires: "elixir", min_level: 2},
          %Prerequisite{skill: "ash", requires: "ecto", min_level: 2}
        ],
        []
      )

    input = %{
      alex_input()
      | graph: graph,
        targets: [%Target{key: "ash", level: 2, origin: :user}]
    }

    assert {:ok, %Outcome{plan: plan}} = Planning.build(input)
    assert List.last(plan.steps).key == "ash"
    assert Enum.sort(List.last(plan.steps).requires) == ["ecto", "elixir"]
    assert ["sql", "elixir", "ecto", "ash"] -- keys(plan.steps) == []
  end

  test "a cycle in custom prerequisites is an error" do
    cyclic =
      Graph.put_skills(
        Graph.new(Catalog.dev()),
        [%Skill{key: "x", name: "X", origin: :ai}, %Skill{key: "y", name: "Y", origin: :ai}],
        [
          %Prerequisite{skill: "x", requires: "y", min_level: 1},
          %Prerequisite{skill: "y", requires: "x", min_level: 1}
        ],
        []
      )

    input = %{alex_input() | graph: cyclic, targets: [%Target{key: "x", level: 2}]}

    assert Planning.build(input) == {:error, {:cycle, ["x", "y"]}}
  end
end
