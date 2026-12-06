defmodule UformWeb.GapsGraphTest do
  @moduledoc """
  Gaps' graph view (M5, D9): a list/graph toggle under the header patches
  `?view=graph`, which draws the goal's skills as a server-rendered SVG,
  prerequisites on the left, in its own sideways-scrolling box.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.{Paths, Profiles}
  alias Uform.Skills.Pack

  setup :register_and_log_in_user

  setup %{scope: scope} do
    %{path: path_fixture(scope, Date.utc_today())}
  end

  test "the toggle offers the list and the graph, the list first", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    # a compact control among the header's actions, not the screen's lead
    assert has_element?(view, "#page > header #gaps-view[role=group]")
    assert has_element?(view, "#gaps-view-list.h-8")
    assert has_element?(view, "#gaps-view-list[aria-pressed=true][phx-click=set_view]")
    assert has_element?(view, "#gaps-view-graph[aria-pressed=false][phx-click=set_view]")
    assert has_element?(view, "#to-learn")
    refute has_element?(view, "#skill-graph")
  end

  test "graph patches the URL and draws every gap and known skill", %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#gaps-view-graph") |> render_click()
    assert_patch(view, ~p"/gaps?view=graph")

    assert has_element?(view, "#gaps-view-graph[aria-pressed=true]")
    assert has_element?(view, ".overflow-x-auto > svg#skill-graph[role=img]")

    {:ok, %{analysis: analysis}} = Paths.preview(scope, Date.utc_today())

    for %{key: key} <- analysis.gaps ++ analysis.met do
      assert has_element?(view, "#skill-graph #skill-graph-node-#{key}")
    end

    assert has_element?(view, "#skill-graph-node-elixir[data-tone=goal]", "Elixir")
    assert has_element?(view, "#skill-graph-node-sql[data-tone=gap]")
    assert has_element?(view, "#skill-graph-node-functional-programming[data-tone=known]")
    assert has_element?(view, "#skill-graph-edge-sql-postgresql")

    assert has_element?(
             view,
             "#skill-graph desc",
             "skills in 4 columns, prerequisites on the left"
           )

    refute has_element?(view, "#to-learn")
    refute has_element?(view, "#left-out")
    assert has_element?(view, "#add-skill")

    # four columns can't fit a phone, or the page below lg: a caption says so
    assert has_element?(view, "#graph-scroll-hint", "Scroll sideways to see all 4 columns")
  end

  test "the graph takes the column's width and never hangs out of it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")

    assert has_element?(view, "#graph-view .overflow-x-auto > svg#skill-graph")
    refute has_element?(view, ~s(#graph-view [style*="--graph-figure"]))
    # below lg the page holds to 48rem, so four columns fit only from lg;
    # three fit from 46.25rem
    assert has_element?(view, "#graph-scroll-hint.sm\\:max-lg\\:flex")
    assert has_element?(view, "#graph-scroll-hint.sm\\:max-\\[46\\.25rem\\]\\:flex")
  end

  test "the graph names itself once and lists its skills for screen readers", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")

    assert has_element?(
             view,
             "[role=region][aria-label='Skill graph, scrolls sideways'] > svg#skill-graph"
           )

    assert has_element?(
             view,
             "svg#skill-graph[aria-labelledby=skill-graph-title][aria-describedby=skill-graph-desc]"
           )

    refute has_element?(view, "#skill-graph-title", "How your skills connect")
    assert has_element?(view, "ul#skill-graph-list.sr-only li", "Ecto")
    assert has_element?(view, "#skill-graph-list li", "builds on Elixir and SQL")
  end

  test "the list button patches back to the list", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")
    assert has_element?(view, "#skill-graph")

    view |> element("#gaps-view-list") |> render_click()
    assert_patch(view, ~p"/gaps")

    assert has_element?(view, "#to-learn")
    refute has_element?(view, "#skill-graph")
  end

  test "an unknown view renders the list", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=bogus")

    assert has_element?(view, "#gaps-view-list[aria-pressed=true]")
    assert has_element?(view, "#to-learn")
    refute has_element?(view, "#skill-graph")

    render_click(view, "set_view", %{"option" => "bogus"})
    assert_patch(view, ~p"/gaps")
    assert has_element?(view, "#to-learn")
  end

  test "the graph view's first render shows its skeleton and the toggle", %{conn: conn} do
    html = conn |> get(~p"/gaps?view=graph") |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.query(document, "#gaps-view-graph[aria-pressed=true]") |> Enum.count() == 1
    assert LazyHTML.query(document, "#gaps-loading") |> Enum.count() == 1
    assert LazyHTML.query(document, "#skill-graph") |> Enum.empty?()
  end

  test "a skill removed in the list shows as excluded in the graph", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#remove-sql") |> render_click()
    view |> element("#confirm-remove-button") |> render_click()
    view |> element("#gaps-view-graph") |> render_click()

    assert has_element?(view, "#skill-graph-node-sql[data-tone=excluded]", "removed")
    assert has_element?(view, "#skill-graph-edge-sql-ecto")
  end

  test "a removed goal skill stays right of the skill it builds on", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#remove-liveview") |> render_click()
    view |> element("#gaps-view-graph") |> render_click()

    assert has_element?(view, "#skill-graph-node-liveview[data-tone=excluded]")
    assert has_element?(view, "#skill-graph-edge-phoenix-liveview")
  end

  test "a skill added in the graph view joins the graph, its full name in the title", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")

    view |> element("#add-skill") |> render_click()

    view
    |> form("#custom-skill-form", %{
      "custom_skill" => %{
        "name" => "Distributed systems with Elixir",
        "builds_on" => "elixir",
        "level" => "2"
      }
    })
    |> render_submit()

    node = "#skill-graph-node-u-distributed-systems-with-elixir"
    assert has_element?(view, "#{node}[data-tone=goal] title", "Distributed systems with Elixir")
    assert has_element?(view, "#{node} text", "Distributed systems…")
    assert has_element?(view, "#skill-graph-edge-elixir-u-distributed-systems-with-elixir")
    # no remove button to land on in the graph, so focus returns to the action
    assert_push_event(view, "focus", %{to: "#add-skill"})
  end

  test "a skill map's names wrap on two lines, as /domain draws them; a catalog goal's keep one",
       %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")

    assert has_element?(
             view,
             "#skill-graph-node-functional-programming text",
             "Functional Programm…"
           )

    assert has_element?(view, "#skill-graph-text rect[height='48']")

    pack = %Pack{
      title: "Scuba diving",
      skills: [
        %Pack.Skill{id: "row-1", name: "Buoyancy control", level: 2, hours: 6, origin: :ai},
        %Pack.Skill{
          id: "row-2",
          name: "Marine life and reef etiquette",
          level: 2,
          hours: 4,
          requires: ["row-1"],
          origin: :ai
        }
      ]
    }

    {:ok, _goal} = Profiles.adopt_pack(scope, pack)
    {:ok, view, _html} = live(conn, ~p"/gaps?view=graph")

    node = "#skill-graph-node-u-marine-life-and-reef-etiquette"
    assert has_element?(view, "#{node} text", "Marine life and reef")
    assert has_element?(view, "#{node} text", "etiquette")
    refute has_element?(view, "#{node} text", "…")
    assert has_element?(view, "#skill-graph-text rect[height='64']")
  end
end
