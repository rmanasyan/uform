defmodule Uform.Skills.GraphTest do
  use ExUnit.Case, async: true

  alias Uform.Skills.{Affinity, Catalog, Graph, Prerequisite, Skill}

  setup_all do
    {:ok, graph: Graph.new(Catalog.dev())}
  end

  test "requires/2 lists direct prerequisites with min levels", %{graph: graph} do
    assert Graph.requires(graph, "liveview") == [{"phoenix", 2}]
    assert Graph.requires(graph, "no-such-skill") == []
  end

  test "affinities_to/2 lists transfers into a skill" do
    skills = for k <- ~w(a b c), do: %Skill{key: k, name: k}
    affinity = %Affinity{from: "a", to: "b", factor: 0.3, note: "shared ideas"}
    graph = Graph.from_parts(skills, [], [affinity])

    assert Graph.affinities_to(graph, "b") == [affinity]
    assert Graph.affinities_to(graph, "c") == []
    assert {:ok, %Skill{key: "a"}} = Graph.skill(graph, "a")
    assert Graph.skill(graph, "zzz") == :error
  end

  test "the dev catalog graph is acyclic", %{graph: graph} do
    assert Graph.acyclic?(graph)
  end

  test "acyclic?/1 detects a cycle" do
    skills = for k <- ~w(a b c), do: %Skill{key: k, name: k}

    prereqs = [
      %Prerequisite{skill: "a", requires: "b", min_level: 1},
      %Prerequisite{skill: "b", requires: "c", min_level: 1},
      %Prerequisite{skill: "c", requires: "a", min_level: 1}
    ]

    refute skills |> Graph.from_parts(prereqs, []) |> Graph.acyclic?()
  end

  test "acyclic?/1 detects a self-loop" do
    graph =
      Graph.from_parts(
        [%Skill{key: "a", name: "a"}],
        [%Prerequisite{skill: "a", requires: "a", min_level: 1}],
        []
      )

    refute Graph.acyclic?(graph)
  end

  test "acyclic?/1 detects a cycle with an acyclic tail" do
    skills = for k <- ~w(a b c), do: %Skill{key: k, name: k}

    prereqs = [
      %Prerequisite{skill: "a", requires: "b", min_level: 1},
      %Prerequisite{skill: "b", requires: "c", min_level: 1},
      %Prerequisite{skill: "c", requires: "b", min_level: 1}
    ]

    refute skills |> Graph.from_parts(prereqs, []) |> Graph.acyclic?()
  end

  test "requires/2 keeps input order" do
    prereqs = [
      %Prerequisite{skill: "a", requires: "z", min_level: 2},
      %Prerequisite{skill: "a", requires: "b", min_level: 1}
    ]

    graph = Graph.from_parts([], prereqs, [])
    assert Graph.requires(graph, "a") == [{"z", 2}, {"b", 1}]
  end

  test "requires/2 keeps the dev catalog order", %{graph: graph} do
    assert Graph.requires(graph, "ecto") == [{"elixir", 2}, {"sql", 2}]
  end
end
