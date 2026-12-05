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

  describe "put_skills/4" do
    setup do
      htmx = %Skill{key: "htmx", name: "htmx", category: "javascript", origin: :user}
      requires_html = %Prerequisite{skill: "htmx", requires: "html", min_level: 2}
      from_react = %Affinity{from: "reactjs", to: "htmx", factor: 0.2, note: "Components."}

      {:ok, htmx: htmx, requires_html: requires_html, from_react: from_react}
    end

    test "merges a custom skill and its edges into the catalog graph", %{graph: graph} = ctx do
      merged = Graph.put_skills(graph, [ctx.htmx], [ctx.requires_html], [ctx.from_react])

      assert Graph.skill(merged, "htmx") == {:ok, ctx.htmx}
      assert Graph.requires(merged, "htmx") == [{"html", 2}]
      assert Graph.affinities_to(merged, "htmx") == [ctx.from_react]
      assert Graph.requires(merged, "liveview") == Graph.requires(graph, "liveview")
      assert map_size(merged.skills) == map_size(graph.skills) + 1
      assert Graph.acyclic?(merged)
    end

    test "replaces skills by key and edges by pair, so merging twice is idempotent",
         %{graph: graph} = ctx do
      once = Graph.put_skills(graph, [ctx.htmx], [ctx.requires_html], [ctx.from_react])
      assert Graph.put_skills(once, [ctx.htmx], [ctx.requires_html], [ctx.from_react]) == once

      renamed = %{ctx.htmx | name: "HTMX", origin: :ai}
      stricter = %{ctx.requires_html | min_level: 3}
      stronger = %{ctx.from_react | factor: 0.3}
      updated = Graph.put_skills(once, [renamed], [stricter], [stronger])

      assert Graph.skill(updated, "htmx") == {:ok, renamed}
      assert Graph.requires(updated, "htmx") == [{"html", 3}]
      assert Graph.affinities_to(updated, "htmx") == [stronger]
    end

    test "adds edges to existing skills after the catalog ones", %{graph: graph} do
      extra = %Prerequisite{skill: "ecto", requires: "postgresql", min_level: 1}
      merged = Graph.put_skills(graph, [], [extra], [])

      assert Graph.requires(merged, "ecto") == [{"elixir", 2}, {"sql", 2}, {"postgresql", 1}]
    end

    test "can create a cycle, which acyclic?/1 reports", %{graph: graph} = ctx do
      back = %Prerequisite{skill: "html", requires: "htmx", min_level: 1}
      merged = Graph.put_skills(graph, [ctx.htmx], [ctx.requires_html, back], [])

      refute Graph.acyclic?(merged)
    end
  end
end
