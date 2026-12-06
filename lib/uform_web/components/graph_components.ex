defmodule UformWeb.GraphComponents do
  @moduledoc """
  Skill graphs drawn on the server as SVG. `skill_graph/1` draws a
  `UformWeb.GraphLayout` at its natural pixel size inside a box that scrolls
  sideways, so a wide graph keeps its geometry on a phone instead of
  shrinking its text. Colours are token utilities (`fill-*`, `stroke-*`),
  and the text takes the page's face. Used by the Gaps screen's graph view.
  """
  use Phoenix.Component

  alias UformWeb.{Format, GraphLayout, PlanText}

  @doc """
  A placed skill graph, prerequisites on the left. The SVG is one image to
  assistive tech, named by `label` (its `<title>`) and described by its size
  ("9 skills in 4 columns, prerequisites on the left", its `<desc>`). An
  `sr-only` list after it (`<id>-list`) gives each skill in the image's
  order: its name, its detail and what it builds on ("Ecto, 6.4 h, builds on
  Elixir and SQL"). The scrolling box is a region of its own name ("Skill
  graph, scrolls sideways") and takes focus, so a keyboard can scroll it.

  Each node is a `<g id="<id>-node-<key>" data-tone>` holding a box, the
  (truncated) name, the detail and a `<title>` with the full name. Each edge
  is a `<path id="<id>-edge-<from>-<to>">`, a curve with no arrowhead.

  Tones: `:goal` takes the amber edge, 2px, so it reads by more than its
  colour; `:gap` a `line-strong` edge on `surface`; `:known` the `sunk`
  fill with muted text; `:excluded` a dashed `line` edge with faint,
  struck-through text.
  """
  attr :id, :string, required: true
  attr :layout, GraphLayout, required: true
  attr :label, :string, required: true, doc: "the graph's accessible name"
  attr :class, :any, default: nil

  def skill_graph(assigns) do
    {node_w, node_h} = GraphLayout.node_size()
    %GraphLayout{nodes: nodes} = layout = assigns.layout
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
              x="12"
              y={if(node.detail, do: 20, else: 29)}
              class={["text-sm font-medium", label_class(node.tone)]}
            >
              {node.label}
            </text>
            <text :if={node.detail} x="12" y="37" class={["text-xs", detail_class(node.tone)]}>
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
