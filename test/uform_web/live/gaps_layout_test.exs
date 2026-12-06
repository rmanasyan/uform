defmodule UformWeb.GapsLayoutTest do
  @moduledoc """
  Gaps after the Hallmark redesign (M3.5, D9): the gaps read as one ledger,
  "Add a skill" holds one place in the header's actions in both views
  (page width, D9), the experience line is said once, each row's
  hours sit in the measured face beside the struck baseline, and focus
  lands on a sensible control when a row is removed, added back or added.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  setup :register_and_log_in_user

  setup %{scope: scope} do
    %{path: path_fixture(scope, Date.utc_today())}
  end

  # The gap rows' keys, in the order the page shows them.
  defp gap_keys(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#to-learn li[id^='gap-']")
    |> LazyHTML.attribute("id")
    |> Enum.map(&String.replace_prefix(&1, "gap-", ""))
  end

  # The key that should take focus once `key` is gone: the next row still
  # there, else the one before it.
  defp next_left(keys, key, left) do
    {before, [^key | rest]} = Enum.split_while(keys, &(&1 != key))
    Enum.find(rest ++ Enum.reverse(before), &(&1 in left))
  end

  # Removes the first row until one is left; returns the last row's key.
  defp remove_all_but_last(view) do
    case gap_keys(view) do
      [last] ->
        last

      [key | _] ->
        render_click(view, "exclude", %{"key" => key})
        assert_push_event(view, "focus", %{to: _})
        remove_all_but_last(view)
    end
  end

  test "Add a skill sits in the header in both views, and the ledger says the experience once",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    assert has_element?(view, "#page > header #gaps-view + #add-skill")
    refute has_element?(view, "#to-learn #add-skill")

    view |> element("#gaps-view-graph") |> render_click()
    assert has_element?(view, "#page > header #gaps-view + #add-skill")
    refute has_element?(view, "#graph-view #add-skill")

    view |> element("#gaps-view-list") |> render_click()
    assert has_element?(view, "#to-learn-total", "for experience")
    refute has_element?(view, "#to-learn li[id^='gap-']", "for experience")
  end

  test "a row's hours are a reading beside the struck baseline", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    assert has_element?(view, "#gap-liveview [data-struck]")
    assert has_element?(view, "#gap-liveview .text-cool", "−")
    assert has_element?(view, "#gap-liveview", "from React.js")
  end

  test "removing a row moves focus to the next row's remove button", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")
    keys = gap_keys(view)

    view |> element("#remove-docker") |> render_click()

    assert_push_event(view, "focus", %{to: to})
    assert to == "#remove-#{next_left(keys, "docker", gap_keys(view))}"
  end

  test "confirming a prerequisite's removal moves focus on the same way", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")
    keys = gap_keys(view)

    view |> element("#remove-sql") |> render_click()
    view |> element("#confirm-remove-button") |> render_click()

    assert_push_event(view, "focus", %{to: to})
    assert to == "#remove-#{next_left(keys, "sql", gap_keys(view))}"
  end

  test "removing the last row moves focus to its Add back", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    last = remove_all_but_last(view)
    render_click(view, "exclude", %{"key" => last})

    assert_push_event(view, "focus", %{to: to})
    assert to == "#include-#{last}"
    assert has_element?(view, "#nothing-to-learn")
  end

  test "adding a skill back moves focus to its row", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#remove-docker") |> render_click()
    assert_push_event(view, "focus", %{to: _})
    view |> element("#include-docker") |> render_click()

    assert_push_event(view, "focus", %{to: "#remove-docker"})
  end

  test "adding a catalog skill moves focus to its new row", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#add-skill") |> render_click()
    view |> form("#catalog-form", %{"q" => "graph"}) |> render_change()
    assert has_element?(view, "#catalog-results label", "GraphQL")

    view
    |> form("#catalog-form", %{"q" => "graph", "key" => "graphql", "level" => "2"})
    |> render_submit()

    assert_push_event(view, "focus", %{to: "#remove-graphql"})
  end

  test "a skill already in the goal says so in sentence case", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#add-skill") |> render_click()
    view |> form("#catalog-form", %{"q" => "elixir"}) |> render_change()

    assert has_element?(view, "#catalog-results label", "Already in your goal")
  end

  test "a custom skill without a name moves focus to the name", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    view |> element("#add-skill") |> render_click()

    view
    |> form("#custom-skill-form", %{"custom_skill" => %{"name" => "", "builds_on" => ""}})
    |> render_submit()

    assert_push_event(view, "focus", %{to: "#custom-name"})
    assert has_element?(view, "#custom-name[aria-invalid=true]")
  end
end
