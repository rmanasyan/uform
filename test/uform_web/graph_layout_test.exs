defmodule UformWeb.GraphLayoutTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Generators
  alias UformWeb.GraphLayout

  doctest UformWeb.GraphLayout

  {node_w, node_h} = UformWeb.GraphLayout.node_size()
  @node_w node_w
  @node_h node_h

  defp gnode(key, label \\ nil),
    do: %{key: key, label: label || key, detail: nil, tone: :gap}

  defp by_key(%GraphLayout{nodes: nodes}), do: Map.new(nodes, &{&1.key, &1})

  defp overlap?(a, b) do
    a.x < b.x + @node_w and b.x < a.x + @node_w and a.y < b.y + @node_h and
      b.y < a.y + @node_h
  end

  test "puts a prerequisite in an earlier column" do
    layout =
      GraphLayout.layout(
        [gnode("phoenix"), gnode("ecto"), gnode("sql")],
        [{"sql", "ecto"}, {"ecto", "phoenix"}]
      )

    n = by_key(layout)
    assert {n["sql"].layer, n["ecto"].layer, n["phoenix"].layer} == {0, 1, 2}
    assert n["sql"].x < n["ecto"].x and n["ecto"].x < n["phoenix"].x

    assert [%{from: "ecto", d: "M" <> _}, %{from: "sql", to: "ecto"}] =
             Enum.sort_by(layout.edges, & &1.from)
  end

  test "edges to unknown keys and self-loops are dropped" do
    layout = GraphLayout.layout([gnode("a"), gnode("b")], [{"a", "a"}, {"a", "zzz"}, {"a", "b"}])
    assert [%{from: "a", to: "b"}] = layout.edges
  end

  test "is deterministic and orders ties by label" do
    nodes = [gnode("k1", "Zed"), gnode("k2", "Alpha"), gnode("k3", "Mid")]
    assert GraphLayout.layout(nodes, []) == GraphLayout.layout(Enum.reverse(nodes), [])
    n = by_key(GraphLayout.layout(nodes, []))
    assert n["k2"].y < n["k3"].y and n["k3"].y < n["k1"].y
  end

  test "truncates long labels and keeps the full title" do
    long = String.duplicate("é", 30)
    [placed] = GraphLayout.layout([gnode("a", long)], []).nodes
    assert String.length(placed.label) == 22
    assert String.ends_with?(placed.label, "…")
    assert placed.title == long
  end

  test "a wide layer of long labels stays inside the box without overlap" do
    long = &"A very long skill name number #{&1}"
    wide = for i <- 1..40, do: gnode("w#{i}", long.(i))
    next = for i <- 1..5, do: gnode("n#{i}", long.(100 + i))
    edges = for i <- 1..5, do: {"w#{i}", "n#{i}"}
    layout = GraphLayout.layout(wide ++ next, edges)

    assert length(layout.nodes) == 45

    for a <- layout.nodes, b <- layout.nodes, a.key < b.key, do: refute(overlap?(a, b))

    for p <- layout.nodes do
      assert p.x + @node_w <= layout.width
      assert p.y + @node_h <= layout.height
      assert String.length(p.label) <= 22
      assert String.ends_with?(p.label, "…")
      assert p.title == Enum.find(wide ++ next, &(&1.key == p.key)).label
    end
  end

  test "an empty graph still has a positive size" do
    assert %GraphLayout{width: w, height: h, nodes: [], edges: []} = GraphLayout.layout([], [])
    assert w > 0 and h > 0
  end

  property "dag scenarios lay out without overlap, edges left to right, inside the box" do
    check all({graph, _levels, _targets} <- Generators.dag_scenario(), max_runs: 50) do
      nodes = Enum.map(graph.skills, fn {key, s} -> gnode(key, s.name) end)

      edges =
        for {key, reqs} <- graph.requires, {req, _min} <- reqs, do: {req, key}

      layout = GraphLayout.layout(nodes, edges)
      n = by_key(layout)

      assert map_size(n) == length(nodes)

      for {from, to} <- edges do
        assert n[from].x + @node_w < n[to].x
      end

      for a <- layout.nodes, b <- layout.nodes, a.key < b.key do
        refute overlap?(a, b)
      end

      for p <- layout.nodes do
        assert p.x >= 0 and p.y >= 0
        assert p.x + @node_w <= layout.width
        assert p.y + @node_h <= layout.height
      end
    end
  end

  property "terminates and places every node on arbitrary edge lists, cycles included" do
    check all(
            keys <- list_of(member_of(~w(a b c d e f g h)), max_length: 8),
            edges <-
              list_of(tuple({member_of(~w(a b c d e f g h x)), member_of(~w(a b c d e f g h))}),
                max_length: 30
              ),
            max_runs: 100
          ) do
      keys = Enum.uniq(keys)
      layout = GraphLayout.layout(Enum.map(keys, &gnode/1), edges)
      assert Enum.sort(Enum.map(layout.nodes, & &1.key)) == Enum.sort(keys)

      for a <- layout.nodes, b <- layout.nodes, a.key < b.key do
        refute overlap?(a, b)
      end
    end
  end
end
