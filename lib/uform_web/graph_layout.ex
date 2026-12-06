defmodule UformWeb.GraphLayout do
  @moduledoc """
  Pure column layout for skill graphs. Prerequisites sit in earlier columns
  (longest-path layering), rows are ordered by a few barycentre sweeps to
  cut crossings, and edges are cubic Béziers from the right middle of the
  prerequisite to the left middle of the dependent. Nodes left in a cycle
  go into one final column. The result is plain geometry for an SVG.
  """

  @node_w 176
  @node_h 48
  @col_gap 48
  @row_gap 12
  @pad 4
  @max_label 22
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
          x: non_neg_integer(),
          y: non_neg_integer(),
          layer: non_neg_integer()
        }

  @enforce_keys [:width, :height, :nodes, :edges]
  defstruct [:width, :height, :nodes, :edges]

  @type t :: %__MODULE__{
          width: pos_integer(),
          height: pos_integer(),
          nodes: [placed()],
          edges: [%{from: String.t(), to: String.t(), d: String.t()}]
        }

  @doc """
  The size of a node box in pixels, as `{width, height}`.

  ## Examples

      iex> UformWeb.GraphLayout.node_size()
      {176, 48}
  """
  @spec node_size() :: {pos_integer(), pos_integer()}
  def node_size, do: {@node_w, @node_h}

  @doc """
  Places the nodes in columns and draws the edges between them. Edges to
  unknown keys, self-loops and duplicates are dropped.

  ## Examples

      iex> nodes = [
      ...>   %{key: "a", label: "A", detail: nil, tone: :gap},
      ...>   %{key: "b", label: "B", detail: nil, tone: :goal}
      ...> ]
      iex> layout = UformWeb.GraphLayout.layout(nodes, [{"a", "b"}])
      iex> Enum.map(layout.nodes, &{&1.key, &1.layer})
      [{"a", 0}, {"b", 1}]
  """
  @spec layout([node_in()], [edge_in()]) :: t()
  def layout(nodes, edges) do
    nodes = nodes |> Enum.uniq_by(& &1.key) |> Enum.sort_by(&{&1.label, &1.key})
    labels = Map.new(nodes, &{&1.key, {&1.label, &1.key}})

    edges =
      edges
      |> Enum.filter(fn {a, b} -> a != b and is_map_key(labels, a) and is_map_key(labels, b) end)
      |> Enum.uniq()

    layers = layer_of(Map.keys(labels), edges)
    columns = order(layers, edges, labels)
    place(nodes, columns, layers, edges)
  end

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

  # Columns as lists of keys, initially ordered by label, then swept.
  defp order(layers, edges, labels) do
    count = if layers == %{}, do: 0, else: Enum.max(Map.values(layers)) + 1

    columns =
      for l <- 0..(count - 1)//1 do
        for({k, ^l} <- layers, do: k) |> Enum.sort_by(&labels[&1])
      end

    preds = Enum.group_by(edges, &elem(&1, 1), &elem(&1, 0))
    succs = Enum.group_by(edges, &elem(&1, 0), &elem(&1, 1))

    Enum.reduce(1..@sweeps, columns, fn i, cols ->
      if rem(i, 2) == 1 do
        sweep(cols, preds, labels)
      else
        cols |> Enum.reverse() |> sweep(succs, labels) |> Enum.reverse()
      end
    end)
  end

  defp sweep([], _neighbours, _labels), do: []

  defp sweep([first | rest], neighbours, labels) do
    {done, _} =
      Enum.map_reduce(rest, first, fn column, fixed ->
        positions = fixed |> Enum.with_index() |> Map.new()

        sorted =
          column
          |> Enum.with_index()
          |> Enum.sort_by(fn {key, idx} ->
            {barycentre(Map.get(neighbours, key, []), positions, idx), labels[key]}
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

  defp place(nodes, columns, layers, edges) do
    rows =
      for {column, x} <- Enum.with_index(columns),
          {key, y} <- Enum.with_index(column),
          into: %{},
          do: {key, {x, y}}

    placed =
      nodes
      |> Enum.map(fn n ->
        {col, row} = Map.fetch!(rows, n.key)

        n
        |> Map.put(:title, n.label)
        |> Map.put(:label, truncate(n.label))
        |> Map.merge(%{x: col_x(col), y: row_y(row), layer: layers[n.key]})
      end)
      |> Enum.sort_by(&{&1.layer, &1.y})

    pos = Map.new(placed, &{&1.key, &1})
    ncols = length(columns)
    nrows = columns |> Enum.map(&length/1) |> Enum.max(fn -> 0 end)

    %__MODULE__{
      width: 2 * @pad + ncols * @node_w + max(ncols - 1, 0) * @col_gap,
      height: 2 * @pad + nrows * @node_h + max(nrows - 1, 0) * @row_gap,
      nodes: placed,
      edges: for({a, b} <- edges, do: %{from: a, to: b, d: curve(pos[a], pos[b])})
    }
  end

  defp col_x(col), do: @pad + col * (@node_w + @col_gap)
  defp row_y(row), do: @pad + row * (@node_h + @row_gap)

  defp curve(from, to) do
    {x1, y1} = {from.x + @node_w, from.y + div(@node_h, 2)}
    {x2, y2} = {to.x, to.y + div(@node_h, 2)}
    dx = div(abs(x2 - x1), 2)
    "M#{x1},#{y1} C#{x1 + dx},#{y1} #{x2 - dx},#{y2} #{x2},#{y2}"
  end

  defp truncate(label) do
    if String.length(label) > @max_label,
      do: String.slice(label, 0, @max_label - 1) <> "…",
      else: label
  end
end
