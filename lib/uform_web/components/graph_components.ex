defmodule UformWeb.GraphComponents do
  @moduledoc """
  Skill graphs drawn on the server as SVG. `skill_graph/1` draws a
  `UformWeb.GraphLayout` at its natural pixel size inside a box that scrolls
  sideways, so a wide graph keeps its geometry on a phone instead of
  shrinking its text; `graph_figure/1` sets it in the page's column as a
  panel at the column's width, with a caption when it scrolls. Colours are
  token utilities (`fill-*`, `stroke-*`), and the text takes the page's
  face. Used by the Gaps screen's graph view and the skill map preview.
  """
  use Phoenix.Component

  import UformWeb.CoreComponents, only: [icon: 1]
  import UformWeb.UformComponents, only: [panel: 1]

  alias UformWeb.{Format, GraphLayout, PlanText}

  # The text's line pitch inside a node, and a line's baseline below its top.
  @line_pitch 17
  @baseline 13

  @doc """
  A skill graph as a figure in the page's column: `skill_graph/1` (with
  `id`, `layout` and `label`) in a panel at the column's width; nothing
  overhangs the column. The graph keeps its size, and where it can't fit it
  scrolls sideways in the panel, and a caption over it (`hint_id`) says so.

  The caption's breakpoints are where each count of columns first fits:
  176 px nodes 48 px apart plus 8 px, the panel's padding and border
  (42 px), and the page (its 48 px of padding, held to 48rem below `lg`),
  with about 17 px to spare for a classic scrollbar. Two or more columns
  below `sm`; three below 46.25rem; four below `lg`; five or more from
  `lg`, since the column stops at 61rem. An empty layout draws nothing.
  """
  attr :id, :string, required: true, doc: "the graph's id, as `skill_graph/1` takes it"
  attr :hint_id, :string, required: true, doc: "the id of the scroll caption"
  attr :layout, GraphLayout, required: true
  attr :label, :string, required: true, doc: "the graph's accessible name"
  attr :class, :any, default: nil, doc: "places the figure"

  def graph_figure(assigns) do
    assigns = assign(assigns, :columns, GraphLayout.columns(assigns.layout))

    ~H"""
    <div :if={@layout.nodes != []} class={@class}>
      <p
        :if={@columns > 1}
        id={@hint_id}
        class={[
          "mt-2 hidden items-center gap-1.5 text-sm text-ink-muted",
          "max-sm:flex",
          @columns > 2 && "sm:max-[46.25rem]:flex",
          @columns > 3 && "sm:max-lg:flex",
          @columns > 4 && "lg:flex"
        ]}
      >
        <.icon name="hero-arrows-right-left-mini" class="size-4 shrink-0 text-ink-faint" />
        Scroll sideways to see all {@columns} columns.
      </p>
      <.panel class="mt-3">
        <.skill_graph id={@id} layout={@layout} label={@label} class="rounded-card p-4 sm:p-5" />
      </.panel>
    </div>
    """
  end

  @doc """
  A placed skill graph, prerequisites on the left. The SVG is one image to
  assistive tech, named by `label` (its `<title>`) and described by its size
  ("9 skills in 4 columns, prerequisites on the left", its `<desc>`). An
  `sr-only` list after it (`<id>-list`) gives each skill in the image's
  order: its name, its detail and what it builds on ("Ecto, 6.4 h, builds on
  Elixir and SQL"). The scrolling box is a region of its own name ("Skill
  graph, scrolls sideways") and takes focus, so a keyboard can scroll it.

  Each node is a `<g id="<id>-node-<key>" data-tone>` holding a box (the
  layout's `node_w` by `node_h`), the name's lines as the layout drew them,
  the detail under them, all centred in the box, and a `<title>` with the
  full name. Each edge is a `<path id="<id>-edge-<from>-<to>">`, a curve
  with no arrowhead. A layout with no nodes draws nothing: no "0 skills"
  image.

  Tones: `:goal` takes the amber edge, 2px, so it reads by more than its
  colour; `:gap` a `line-strong` edge on `surface`; `:known` the `sunk`
  fill with muted text; `:excluded` a dashed `line` edge with faint,
  struck-through text.
  """
  attr :id, :string, required: true
  attr :layout, GraphLayout, required: true
  attr :label, :string, required: true, doc: "the graph's accessible name"
  attr :class, :any, default: nil

  def skill_graph(%{layout: %GraphLayout{nodes: []}} = assigns), do: ~H""

  def skill_graph(assigns) do
    %GraphLayout{nodes: nodes, node_w: node_w, node_h: node_h} = layout = assigns.layout
    columns = GraphLayout.columns(layout)

    assigns =
      assign(assigns,
        node_w: node_w,
        node_h: node_h,
        summary:
          "#{length(nodes)} #{Format.noun(length(nodes), "skill")} in #{columns} " <>
            "#{Format.noun(columns, "column")}, prerequisites on the left",
        items: items(layout)
      )

    ~H"""
    <div
      class={["overflow-x-auto", @class]}
      role="region"
      aria-label="Skill graph, scrolls sideways"
      tabindex="0"
    >
      <svg
        id={@id}
        role="img"
        aria-labelledby={"#{@id}-title"}
        aria-describedby={"#{@id}-desc"}
        width={@layout.width}
        height={@layout.height}
        viewBox={"0 0 #{@layout.width} #{@layout.height}"}
      >
        <title id={"#{@id}-title"}>{@label}</title>
        <desc id={"#{@id}-desc"}>{@summary}</desc>
        <defs>
          <clipPath id={"#{@id}-text"}>
            <rect x="0" y="0" width={@node_w - 8} height={@node_h} />
          </clipPath>
        </defs>
        <path
          :for={edge <- @layout.edges}
          id={"#{@id}-edge-#{edge.from}-#{edge.to}"}
          d={edge.d}
          class="fill-none stroke-line-strong"
        />
        <g
          :for={node <- @layout.nodes}
          id={"#{@id}-node-#{node.key}"}
          data-tone={node.tone}
          transform={"translate(#{node.x} #{node.y})"}
        >
          <title>{node.title}</title>
          <.node_box tone={node.tone} width={@node_w} height={@node_h} />
          <g clip-path={"url(##{@id}-text)"}>
            <text
              :for={{line, y} <- label_lines(node, @node_h)}
              x="12"
              y={y}
              class={["text-sm font-medium", label_class(node.tone)]}
            >
              {line}
            </text>
            <text
              :if={node.detail}
              x="12"
              y={detail_y(node, @node_h)}
              class={["text-xs", detail_class(node.tone)]}
            >
              {node.detail}
            </text>
          </g>
        </g>
      </svg>
      <ul id={"#{@id}-list"} class="sr-only">
        <li :for={item <- @items}>{item}</li>
      </ul>
    </div>
    """
  end

  # The text lines (the name's, then the detail) sit centred in the box at
  # one pitch: in a 48 px box a name and a detail land on 20 and 37, a name
  # alone on 29.
  defp label_lines(node, height) do
    ys = baselines(node, height)
    Enum.zip(node.lines, ys)
  end

  defp detail_y(node, height), do: node |> baselines(height) |> List.last()

  defp baselines(node, height) do
    count = length(node.lines) + if(node.detail, do: 1, else: 0)
    top = (height - count * @line_pitch) / 2
    for i <- 0..(count - 1), do: round(top + @baseline + i * @line_pitch)
  end

  # One line per skill for screen readers: name, detail, and the skills
  # it builds on (by name, alphabetically).
  defp items(%GraphLayout{nodes: nodes, edges: edges}) do
    titles = Map.new(nodes, &{&1.key, &1.title})
    builds_on = Enum.group_by(edges, & &1.to, &Map.fetch!(titles, &1.from))

    for node <- nodes do
      prerequisites = builds_on |> Map.get(node.key, []) |> Enum.sort()

      [
        node.title,
        node.detail,
        prerequisites != [] && "builds on " <> PlanText.join(prerequisites)
      ]
      |> Enum.filter(& &1)
      |> Enum.join(", ")
    end
  end

  attr :tone, :atom, required: true
  attr :width, :integer, required: true
  attr :height, :integer, required: true

  # The box sits inside the node's bounds: a stroke is centred on its edge,
  # so the box is inset by half the stroke's width.
  defp node_box(assigns) do
    inset = if assigns.tone == :goal, do: 1, else: 0.5
    assigns = assign(assigns, :inset, inset)

    ~H"""
    <rect
      x={@inset}
      y={@inset}
      width={@width - 2 * @inset}
      height={@height - 2 * @inset}
      rx="6"
      stroke-dasharray={@tone == :excluded && "4 3"}
      class={box_class(@tone)}
    />
    """
  end

  defp box_class(:goal), do: "fill-surface stroke-primary stroke-2"
  defp box_class(:gap), do: "fill-surface stroke-line-strong"
  defp box_class(:known), do: "fill-sunk stroke-line"
  defp box_class(:excluded), do: "fill-canvas stroke-line"

  defp label_class(:known), do: "fill-ink-muted"
  defp label_class(:excluded), do: "fill-ink-faint line-through"
  defp label_class(_tone), do: "fill-ink"

  defp detail_class(:excluded), do: "fill-ink-faint"
  defp detail_class(_tone), do: "fill-ink-muted"
end
