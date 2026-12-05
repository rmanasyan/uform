defmodule Uform.Planning.GapAnalysisTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.{GapAnalysis, Requirement, Target}
  alias Uform.Skills.{Catalog, Graph, Prerequisite, Skill}

  defp skill(key), do: %Skill{key: key, name: key, category: "x", origin: :kit}

  defp pre(skill, requires, min),
    do: %Prerequisite{skill: skill, requires: requires, min_level: min}

  defp graph do
    Graph.from_parts(
      Enum.map(~w(g p q r), &skill/1),
      [pre("g", "p", 2), pre("q", "p", 3), pre("p", "r", 1)],
      []
    )
  end

  defp analyze(levels, targets, excluded \\ []),
    do: GapAnalysis.analyze(graph(), levels, targets, MapSet.new(excluded))

  defp find(list, key), do: Enum.find(list, &(&1.key == key))

  test "goal skills below target are gaps with :goal reason" do
    res = analyze(%{"g" => 1, "p" => 4, "r" => 4}, [%Target{key: "g", level: 3}])
    assert [%Requirement{key: "g", current: 1, target: 3, reasons: [:goal]}] = res.gaps
  end

  test "prerequisites are pulled in transitively with the highest min level" do
    targets = [%Target{key: "g", level: 3}, %Target{key: "q", level: 2}]
    res = analyze(%{}, targets)
    p = find(res.gaps, "p")
    assert p.target == 3
    assert {:prerequisite_of, "g"} in p.reasons
    assert {:prerequisite_of, "q"} in p.reasons
    assert find(res.gaps, "r").target == 1
    assert {:prerequisite_of, "p"} in find(res.gaps, "r").reasons
    assert Enum.map(res.gaps, & &1.key) == ["g", "p", "q", "r"]
  end

  test "prerequisites inherit core importance" do
    targets = [
      %Target{key: "g", level: 3, importance: :recommended},
      %Target{key: "q", level: 2, importance: :core}
    ]

    res = analyze(%{}, targets)
    assert find(res.gaps, "p").importance == :core
    only_rec = analyze(%{}, [hd(targets)])
    assert find(only_rec.gaps, "p").importance == :recommended
  end

  test "skills at or above target are met" do
    res = analyze(%{"g" => 3, "p" => 2, "r" => 1}, [%Target{key: "g", level: 3}])
    assert res.gaps == []
    assert Enum.map(res.met, & &1.key) == ["g"]
  end

  test "prerequisites of already-met skills are not required" do
    g = Graph.from_parts([skill("a"), skill("b")], [pre("b", "a", 3)], [])
    res = GapAnalysis.analyze(g, %{"b" => 3}, [%Target{key: "b", level: 2}], MapSet.new())
    assert Enum.map(res.met, & &1.key) == ["b"]
    assert res.gaps == []
    assert res.assumed == []
  end

  test "excluded prerequisite is assumed, not a gap" do
    res = analyze(%{}, [%Target{key: "g", level: 3}], ["p"])
    assert Enum.map(res.gaps, & &1.key) == ["g"]
    assert [%{key: "p", needed_by: ["g"]}] = res.assumed
  end

  test "goal already met returns no gaps" do
    res = analyze(%{"g" => 4, "p" => 4, "r" => 4}, [%Target{key: "g", level: 2}])
    assert res.gaps == []
  end

  test "a prerequisite cycle terminates with the highest levels" do
    g =
      Graph.from_parts([skill("a"), skill("b")], [pre("a", "b", 2), pre("b", "a", 3)], [])

    res = GapAnalysis.analyze(g, %{}, [%Target{key: "a", level: 1}], MapSet.new())
    assert [%{key: "a", target: 3}, %{key: "b", target: 2}] = res.gaps
  end

  test "a later core target re-expands a subtree first reached as recommended" do
    targets = [
      %Target{key: "g", level: 3, importance: :recommended},
      %Target{key: "q", level: 2, importance: :core}
    ]

    res = analyze(%{}, targets)
    assert find(res.gaps, "p").importance == :core
    assert find(res.gaps, "r").importance == :core

    reversed = analyze(%{}, Enum.reverse(targets))
    assert find(reversed.gaps, "r").importance == :core
  end

  test "alex needs sql 1→2 as a prerequisite of postgresql and ecto" do
    levels = %{
      "javascript" => 4,
      "typescript" => 4,
      "reactjs" => 4,
      "nextjs" => 3,
      "html" => 4,
      "css" => 4,
      "tailwind" => 3,
      "jest" => 3,
      "git" => 3,
      "nodejs" => 2,
      "rest-api" => 3,
      "graphql" => 2,
      "sql" => 1,
      "docker" => 1,
      "linux" => 1,
      "figma" => 2
    }

    catalog = Catalog.dev()
    {:ok, template} = Catalog.goal_template(catalog, "elixir-backend-developer")
    res = GapAnalysis.analyze(Graph.new(catalog), levels, template.targets, MapSet.new())

    sql = find(res.gaps, "sql")
    assert %Requirement{current: 1, target: 2} = sql
    assert {:prerequisite_of, "postgresql"} in sql.reasons
    assert {:prerequisite_of, "ecto"} in sql.reasons
    refute Enum.any?(res.gaps ++ res.met, &(&1.key == "api"))
  end
end
