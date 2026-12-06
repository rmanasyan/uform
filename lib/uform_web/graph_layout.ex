defmodule UformWeb.GraphLayout do
  @moduledoc """
  Pure column layout for skill graphs. Prerequisites sit in earlier columns
  (longest-path layering), and rows are ordered by a few barycentre sweeps to
  cut crossings. An edge that skips columns runs through a virtual slot (a
  free row) in each column it crosses, so it never passes under a box and
  reads as a link that isn't there; the slots join the sweeps but are never
  returned. On ties, the goal's skills and gaps sit above known and removed
  ones, and skills with no edges go last. Edges are cubic Béziers from the
  right middle of the prerequisite to the left middle of the dependent,
  level through each slot. Nodes left in a cycle go into one final column.
  The result is plain geometry for an SVG.

  A label takes one line by default, cut at 20 graphemes. With
  `label_lines: 2` (names from outside the catalog run longer) it wraps on
  word boundaries into at most two lines of 20, and the boxes grow to fit
  (`node_size/1`); the layout carries its box size as `node_w` and `node_h`.
  """

  @node_w 176
  @node_h 48
  # Two label lines and the detail, at the same 17 px line pitch.
  @node_h_two 64
  @col_gap 48
  @row_gap 12
  @pad 4
  @max_label 20
  @sweeps 4

  @type tone :: :goal | :gap | :known | :excluded
  @type node_in :: %{
          key: String.t(),
          label: String.t(),
          detail: String.t() | nil,
          tone: tone()
        }
  @type edge_in :: {prerequisite :: String.t(), dependent :: String.t()}
  @type placed :: %{
          key: String.t(),
          label: String.t(),
          detail: String.t() | nil,
          tone: tone(),
          title: String.t(),
          lines: [String.t()],
          x: non_neg_integer(),
          y: non_neg_integer(),
          layer: non_neg_integer()
        }

  @enforce_keys [:width, :height, :nodes, :edges]
  defstruct [:width, :height, :nodes, :edges, node_w: @node_w, node_h: @node_h]

  @type t :: %__MODULE__{
          width: pos_integer(),
          height: pos_integer(),
          nodes: [placed()],
          edges: [%{from: String.t(), to: String.t(), d: String.t()}],
          node_w: pos_integer(),
          node_h: pos_integer()
        }

  @type opts :: [label_lines: 1 | 2]

  @doc """
  The size of a node box in pixels, as `{width, height}`, for the same
  `opts` as `layout/3`.

  ## Examples

      iex> UformWeb.GraphLayout.node_size()
      {176, 48}
      iex> UformWeb.GraphLayout.node_size(label_lines: 2)
      {176, 64}
  """
  @spec node_size(opts()) :: {pos_integer(), pos_integer()}
  def node_size(opts \\ []) do
    case label_lines(opts) do
      1 -> {@node_w, @node_h}
      2 -> {@node_w, @node_h_two}
    end
  end

  defp label_lines(opts) do
    case Keyword.get(opts, :label_lines, 1) do
      lines when lines in [1, 2] -> lines
      other -> raise ArgumentError, "label_lines must be 1 or 2, got: #{inspect(other)}"
    end
  end

  @doc """
  Places the nodes in columns and draws the edges between them. Edges to
  unknown keys, self-loops and duplicates are dropped. `title` keeps each
  label whole, and `lines` holds it as drawn: by default one line, a label
  longer than 20 graphemes cut to 19 and an ellipsis (`label` is that line);
  with `label_lines: 2`, wrapped on word boundaries into at most two lines
  of 20, the second cut the same way (a word longer than a line breaks
  inside it).

  ## Examples

      iex> nodes = [
      ...>   %{key: "a", label: "A", detail: nil, tone: :gap},
      ...>   %{key: "b", label: "B", detail: nil, tone: :goal}
      ...> ]
      iex> layout = UformWeb.GraphLayout.layout(nodes, [{"a", "b"}])
      iex> Enum.map(layout.nodes, &{&1.key, &1.layer})
      [{"a", 0}, {"b", 1}]

      iex> name = "Phoenix LiveView with function components"
      iex> [placed] = UformWeb.GraphLayout.layout([%{key: "lv", label: name, detail: nil, tone: :goal}], []).nodes
      iex> {placed.label, placed.title == name}
      {"Phoenix LiveView wi…", true}

      iex> name = "Underwater housings and ports for compact cameras"
      iex> [placed] = UformWeb.GraphLayout.layout([%{key: "h", label: name, detail: nil, tone: :goal}], [], label_lines: 2).nodes
      iex> placed.lines
      ["Underwater housings", "and ports for compa…"]
  """
  @spec layout([node_in()], [edge_in()], opts()) :: t()
  def layout(nodes, edges, opts \\ []) do
    lines = label_lines(opts)
    {node_w, node_h} = node_size(opts)

    nodes = nodes |> Enum.uniq_by(& &1.key) |> Enum.sort_by(&{&1.label, &1.key})
    known = MapSet.new(nodes, & &1.key)

    edges =
      edges
      |> Enum.filter(fn {a, b} -> a != b and a in known and b in known end)
      |> Enum.uniq()

    layers = layer_of(Enum.map(nodes, & &1.key), edges)
    {chains, links} = split(edges, layers)
    ties = ties(nodes, edges, chains)
    columns = order(layers, chains, links, ties)
    box = %{w: node_w, h: node_h, lines: lines}
    place(nodes, columns, layers, edges, chains, box)
  end

  @doc """
  How many columns a layout has.

  ## Examples

      iex> nodes = [
      ...>   %{key: "a", label: "A", detail: nil, tone: :gap},
      ...>   %{key: "b", label: "B", detail: nil, tone: :goal}
      ...> ]
      iex> UformWeb.GraphLayout.columns(UformWeb.GraphLayout.layout(nodes, [{"a", "b"}]))
      2
  """
  @spec columns(t()) :: non_neg_integer()
  def columns(%__MODULE__{nodes: nodes}), do: nodes |> Enum.uniq_by(& &1.layer) |> length()

  # Longest-path layering by Kahn's algorithm; whatever a cycle keeps
  # blocked lands in one extra final layer.
  defp layer_of(keys, edges) do
    indegree =
      Enum.reduce(edges, Map.new(keys, &{&1, 0}), fn {_, b}, acc ->
        Map.update!(acc, b, &(&1 + 1))
      end)

    out = Enum.group_by(edges, &elem(&1, 0), &elem(&1, 1))
    ready = for {k, 0} <- indegree, do: k
    {layers, _} = kahn(ready, indegree, out, Map.new(ready, &{&1, 0}))

    case Enum.reject(keys, &is_map_key(layers, &1)) do
      [] ->
        layers

      stuck ->
        last = if layers == %{}, do: 0, else: Enum.max(Map.values(layers)) + 1
        Enum.reduce(stuck, layers, &Map.put(&2, &1, last))
    end
  end

  defp kahn([], indegree, _out, layers), do: {layers, indegree}

  defp kahn([key | rest], indegree, out, layers) do
    {rest, indegree, layers} =
      Enum.reduce(Map.get(out, key, []), {rest, indegree, layers}, fn next, {queue, deg, lay} ->
        lay = Map.update(lay, next, lay[key] + 1, &max(&1, lay[key] + 1))
        deg = Map.update!(deg, next, &(&1 - 1))
        if deg[next] == 0, do: {queue ++ [next], deg, lay}, else: {queue, deg, lay}
      end)

    kahn(rest, indegree, out, layers)
  end

  # An edge that spans more than one column becomes a chain through one
  # virtual slot per column in between (`{from, to, layer}`), so the sweeps
  # see it and the route has a free row to pass through. Returns each edge's
  # virtual slots and the one-column links between neighbours. An edge that
  # points back or stays in its column (only inside a cycle) gets no link.
  defp split(edges, layers) do
    Enum.reduce(edges, {%{}, []}, fn {a, b} = edge, {chains, links} ->
      span = layers[b] - layers[a]
      via = for l <- (layers[a] + 1)..(layers[b] - 1)//1, do: {a, b, l}
      path = [a | via] ++ [b]

      links =
        if span >= 1, do: Enum.zip(path, tl(path)) ++ links, else: links

      {Map.put(chains, edge, via), links}
    end)
  end

  # How rows break ties, for every item: skills with no edges last, then
  # the goal's skills and gaps above known and removed ones, then virtual
  # slots, then by label.
  defp ties(nodes, edges, chains) do
    connected = MapSet.new(Enum.flat_map(edges, &Tuple.to_list/1))

    real =
      Map.new(nodes, fn n ->
        isolated = if n.key in connected, do: 0, else: 1
        {n.key, {isolated, tone_rank(n.tone), n.label, n.key}}
      end)

    for {_edge, via} <- chains, slot <- via, into: real, do: {slot, {0, 2, "", slot}}
  end

  defp tone_rank(tone) when tone in [:goal, :gap], do: 0
  defp tone_rank(_tone), do: 1

  defp layer({_a, _b, l}, _layers), do: l
  defp layer(key, layers), do: Map.fetch!(layers, key)

  # Columns as lists of items (keys and virtual slots), first by their ties,
  # then swept down and up by barycentre; the last sweep orders column 0 by
  # everything it leads to.
  defp order(layers, chains, links, ties) do
    items = Map.keys(layers) ++ Enum.flat_map(Map.values(chains), & &1)
    by_layer = Enum.group_by(items, &layer(&1, layers))
    count = map_size(by_layer)

    columns =
      for l <- 0..(count - 1)//1 do
        by_layer |> Map.get(l, []) |> Enum.sort_by(&ties[&1])
      end

    preds = Enum.group_by(links, &elem(&1, 1), &elem(&1, 0))
    succs = Enum.group_by(links, &elem(&1, 0), &elem(&1, 1))

    Enum.reduce(1..@sweeps, columns, fn i, cols ->
      if rem(i, 2) == 1 do
        sweep(cols, preds, ties)
      else
        cols |> Enum.reverse() |> sweep(succs, ties) |> Enum.reverse()
      end
    end)
  end

  defp sweep([], _neighbours, _ties), do: []

  defp sweep([first | rest], neighbours, ties) do
    {done, _} =
      Enum.map_reduce(rest, first, fn column, fixed ->
        positions = fixed |> Enum.with_index() |> Map.new()

        sorted =
          column
          |> Enum.with_index()
          |> Enum.sort_by(fn {item, idx} ->
            {isolated, _, _, _} = tie = ties[item]
            {isolated, barycentre(Map.get(neighbours, item, []), positions, idx), tie}
          end)
          |> Enum.map(&elem(&1, 0))

        {sorted, sorted}
      end)

    [first | done]
  end

  defp barycentre(neighbours, positions, own_idx) do
    case Enum.flat_map(neighbours, &List.wrap(positions[&1])) do
      [] -> own_idx * 1.0
      ps -> Enum.sum(ps) / length(ps)
    end
  end

  defp place(nodes, columns, layers, edges, chains, box) do
    pos =
      for {column, col} <- Enum.with_index(columns),
          {item, row} <- Enum.with_index(column),
          into: %{},
          do: {item, {col_x(col, box), row_y(row, box)}}

    placed =
      nodes
      |> Enum.map(fn n ->
        {x, y} = Map.fetch!(pos, n.key)

        n
        |> Map.put(:title, n.label)
        |> Map.put(:label, truncate(n.label))
        |> Map.merge(%{lines: wrap(n.label, box.lines), x: x, y: y, layer: layers[n.key]})
      end)
      |> Enum.sort_by(&{&1.layer, &1.y})

    ncols = length(columns)
    nrows = columns |> Enum.map(&length/1) |> Enum.max(fn -> 0 end)

    %__MODULE__{
      width: 2 * @pad + ncols * box.w + max(ncols - 1, 0) * @col_gap,
      height: 2 * @pad + nrows * box.h + max(nrows - 1, 0) * @row_gap,
      nodes: placed,
      edges:
        for {a, b} = edge <- edges do
          %{from: a, to: b, d: route([a | chains[edge]] ++ [b], pos, box)}
        end,
      node_w: box.w,
      node_h: box.h
    }
  end

  defp col_x(col, box), do: @pad + col * (box.w + @col_gap)
  defp row_y(row, box), do: @pad + row * (box.h + @row_gap)

  # One smooth path: a cubic from each box's right middle to the next one's
  # left middle (level at both ends), and straight across each virtual slot.
  defp route([first | rest], pos, %{w: w, h: h}) do
    {x, y} = Map.fetch!(pos, first)
    start = {x + w, y + div(h, 2)}

    {d, _end} =
      Enum.reduce(rest, {"M#{x + w},#{y + div(h, 2)}", start}, fn item, {d, {x1, y1}} ->
        {x2, top} = Map.fetch!(pos, item)
        y2 = top + div(h, 2)
        dx = div(abs(x2 - x1), 2)
        d = d <> " C#{x1 + dx},#{y1} #{x2 - dx},#{y2} #{x2},#{y2}"

        case item do
          {_a, _b, _l} -> {d <> " L#{x2 + w},#{y2}", {x2 + w, y2}}
          _key -> {d, {x2, y2}}
        end
      end)

    d
  end

  defp truncate(label) do
    if String.length(label) > @max_label,
      do: String.slice(label, 0, @max_label - 1) <> "…",
      else: label
  end

  # The label as drawn: one line, cut; or up to two lines broken at the
  # last space that keeps the first line within 20 graphemes (inside the
  # word when there is none), the rest on the second line, cut.
  defp wrap(label, 1), do: [truncate(label)]

  defp wrap(label, 2) do
    if String.length(label) <= @max_label do
      [label]
    else
      case break(label) do
        {first, ""} -> [first]
        {first, rest} -> [first, truncate(rest)]
      end
    end
  end

  defp break(label) do
    words = String.split(label)

    {first, rest} =
      Enum.reduce_while(Enum.with_index(words), {[], []}, fn {word, i}, {line, _rest} ->
        candidate = Enum.join(line ++ [word], " ")

        if String.length(candidate) <= @max_label,
          do: {:cont, {line ++ [word], Enum.drop(words, i + 1)}},
          else: {:halt, {line, Enum.drop(words, i)}}
      end)

    case first do
      [] ->
        {head, tail} = String.split_at(label, @max_label)
        {head, String.trim_leading(tail)}

      _ ->
        {Enum.join(first, " "), Enum.join(rest, " ")}
    end
  end
end
