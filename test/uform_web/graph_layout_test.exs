defmodule UformWeb.GraphLayoutTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Generators
  alias UformWeb.GraphLayout

  doctest UformWeb.GraphLayout

  {node_w, node_h} = UformWeb.GraphLayout.node_size()
  @node_w node_w
  @node_h node_h

  defp gnode(key, label \\ nil, tone \\ :gap),
    do: %{key: key, label: label || key, detail: nil, tone: tone}

  defp by_key(%GraphLayout{nodes: nodes}), do: Map.new(nodes, &{&1.key, &1})

  # The path's y at `x`. `d` is "M x,y" followed by "C x1,y1 x2,y2 x,y" and
  # "L x,y" segments that run left to right; a cubic's x is monotone (its
  # control points sit between its ends), so bisection finds its t.
  defp path_y(d, x) do
    d
    |> segments()
    |> Enum.find_value(fn
      {:line, {x0, y0}, {x1, y1}} when x0 <= x and x <= x1 ->
        if x1 == x0, do: y0, else: y0 + (y1 - y0) * (x - x0) / (x1 - x0)

      {:cubic, p0, c1, c2, {x1, _} = p1} when elem(p0, 0) <= x and x <= x1 ->
        p0 |> bezier(c1, c2, p1, solve_t(p0, c1, c2, p1, x, 0.0, 1.0, 40)) |> elem(1)

      _segment ->
        nil
    end)
  end

  defp segments(d) do
    ~r/([MCL])([^MCL]*)/
    |> Regex.scan(d, capture: :all_but_first)
    |> Enum.flat_map_reduce(nil, fn [cmd, args], current ->
      points =
        ~r/-?\d+(?:\.\d+)?/
        |> Regex.scan(args)
        |> List.flatten()
        |> Enum.map(&elem(Float.parse(&1), 0))
        |> Enum.chunk_every(2)
        |> Enum.map(&List.to_tuple/1)

      case {cmd, points} do
        {"M", [p]} -> {[], p}
        {"L", [p]} -> {[{:line, current, p}], p}
        {"C", [c1, c2, p]} -> {[{:cubic, current, c1, c2, p}], p}
      end
    end)
    |> elem(0)
  end

  defp solve_t(_p0, _c1, _c2, _p1, _x, lo, hi, 0), do: (lo + hi) / 2

  defp solve_t(p0, c1, c2, p1, x, lo, hi, n) do
    mid = (lo + hi) / 2

    if elem(bezier(p0, c1, c2, p1, mid), 0) < x,
      do: solve_t(p0, c1, c2, p1, x, mid, hi, n - 1),
      else: solve_t(p0, c1, c2, p1, x, lo, mid, n - 1)
  end

  defp bezier({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}, t) do
    u = 1 - t

    at = fn a, b, c, d ->
      u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d
    end

    {at.(x0, x1, x2, x3), at.(y0, y1, y2, y3)}
  end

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
    assert String.length(placed.label) == 20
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
      assert String.length(p.label) <= 20
      assert String.ends_with?(p.label, "…")
      assert p.title == Enum.find(wide ++ next, &(&1.key == p.key)).label
    end
  end

  test "an edge that skips a column goes round the node in that column" do
    # elixir sits in column 1 between sql and ecto; sql -> ecto must not run
    # through it, or it reads as "sql builds elixir"
    layout =
      GraphLayout.layout(
        [gnode("fp"), gnode("sql"), gnode("elixir"), gnode("ecto")],
        [{"fp", "elixir"}, {"elixir", "ecto"}, {"sql", "ecto"}]
      )

    n = by_key(layout)
    %{d: d} = Enum.find(layout.edges, &(&1.from == "sql"))
    assert n["elixir"].layer == 1

    for x <- [n["elixir"].x, n["elixir"].x + div(@node_w, 2), n["elixir"].x + @node_w] do
      y = path_y(d, x)
      refute n["elixir"].y <= y and y <= n["elixir"].y + @node_h
    end

    # the route ends where a one-column edge would: on the dependent's left middle
    assert String.ends_with?(d, " #{n["ecto"].x},#{n["ecto"].y + div(@node_h, 2)}")
    assert layout.height >= 2 * @node_h
  end

  test "connected skills come first, the goal's and gaps above known and removed" do
    nodes = [
      gnode("lone", "Aaa"),
      gnode("old", "Bbb", :excluded),
      gnode("know", "Ccc", :known),
      gnode("goal", "Ddd", :goal),
      gnode("gap", "Eee", :gap),
      gnode("t", "Target", :goal)
    ]

    edges = for k <- ~w(old know goal gap), do: {k, "t"}
    n = by_key(GraphLayout.layout(nodes, edges))

    rows = ~w(goal gap old know lone) |> Enum.map(&n[&1]) |> Enum.sort_by(& &1.y)
    assert Enum.map(rows, & &1.key) == ~w(goal gap old know lone)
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

  property "an edge that skips columns never runs through a node in them" do
    check all({graph, _levels, _targets} <- Generators.dag_scenario(), max_runs: 50) do
      nodes = Enum.map(graph.skills, fn {key, s} -> gnode(key, s.name) end)
      edges = for {key, reqs} <- graph.requires, {req, _min} <- reqs, do: {req, key}

      layout = GraphLayout.layout(nodes, edges)
      n = by_key(layout)
      columns = Enum.group_by(layout.nodes, & &1.layer)
      routes = Map.new(layout.edges, &{{&1.from, &1.to}, &1.d})

      for {from, to} <- edges,
          layer <- (n[from].layer + 1)..(n[to].layer - 1)//1,
          node <- Map.get(columns, layer, []),
          x <- [node.x, node.x + div(@node_w, 2), node.x + @node_w] do
        y = path_y(Map.fetch!(routes, {from, to}), x)

        refute node.y <= y and y <= node.y + @node_h,
               "#{from} -> #{to} runs through #{node.key} at x #{x}"
      end

      for p <- layout.nodes, do: assert(p.y + @node_h <= layout.height)
    end
  end

  describe "label_lines: 2" do
    defp overlap?(a, b, %GraphLayout{node_w: w, node_h: h}) do
      a.x < b.x + w and b.x < a.x + w and a.y < b.y + h and b.y < a.y + h
    end

    test "the default is one line, and the boxes keep their size" do
      layout = GraphLayout.layout([gnode("a", "A short name")], [])

      assert {layout.node_w, layout.node_h} == {@node_w, @node_h}
      assert GraphLayout.node_size() == GraphLayout.node_size(label_lines: 1)
      assert [%{label: "A short name", lines: ["A short name"]}] = layout.nodes
    end

    test "wraps on word boundaries into two lines of 20, the second cut" do
      wrap = fn label ->
        [placed] = GraphLayout.layout([gnode("a", label)], [], label_lines: 2).nodes
        placed.lines
      end

      assert wrap.("Strobe lighting") == ["Strobe lighting"]
      assert wrap.("Scuba diving certification") == ["Scuba diving", "certification"]

      assert wrap.("Marine life and reef etiquette for photographers") ==
               ["Marine life and reef", "etiquette for photo…"]

      # a word longer than a line breaks inside it
      assert wrap.("Unterwasserfotografiegrundlagen kurs") ==
               ["Unterwasserfotografi", "egrundlagen kurs"]

      for label <- ["Scuba diving certification", String.duplicate("word ", 12)],
          line <- wrap.(label),
          do: assert(String.length(line) <= 20)
    end

    test "the boxes grow to fit, and the layout carries their size" do
      layout = GraphLayout.layout([gnode("a"), gnode("b")], [{"a", "b"}], label_lines: 2)
      {w, h} = GraphLayout.node_size(label_lines: 2)

      assert {layout.node_w, layout.node_h} == {w, h}
      assert h > @node_h
      assert layout.height == 2 * 4 + h
    end

    test "an unknown option value is an argument error" do
      assert_raise ArgumentError, fn -> GraphLayout.layout([], [], label_lines: 3) end
    end

    property "dag scenarios with long names lay out without overlap, inside the box" do
      check all({graph, _levels, _targets} <- Generators.dag_scenario(), max_runs: 50) do
        nodes = Enum.map(graph.skills, fn {key, s} -> gnode(key, s.name <> " and more words") end)
        edges = for {key, reqs} <- graph.requires, {req, _min} <- reqs, do: {req, key}

        layout = GraphLayout.layout(nodes, edges, label_lines: 2)
        n = by_key(layout)

        for {from, to} <- edges, do: assert(n[from].x + layout.node_w < n[to].x)

        for a <- layout.nodes, b <- layout.nodes, a.key < b.key do
          refute overlap?(a, b, layout)
        end

        for p <- layout.nodes do
          assert p.x + layout.node_w <= layout.width
          assert p.y + layout.node_h <= layout.height
          assert length(p.lines) in [1, 2]
          assert Enum.all?(p.lines, &(String.length(&1) <= 20))
        end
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
