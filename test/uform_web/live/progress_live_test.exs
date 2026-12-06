defmodule UformWeb.ProgressLiveTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.{Demo, Paths, Profiles}
  alias Uform.Skills.Pack
  alias UformWeb.Format

  setup :register_and_log_in_user

  # The demo replans once: version 2 drops Docker, as the landing page shows.
  describe "with the demo path" do
    setup %{scope: scope} do
      {:ok, _path} = Demo.seed(scope, Date.utc_today())
      # a stored explanation keeps these tests from starting a model call
      replan_coach_fixture(scope)
    end

    test "lists every version with what changed", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(view, "#versions #version-2", "Version 2")
      assert has_element?(view, "#version-2", "active")
      assert has_element?(view, "#version-2", "Removed")
      assert has_element?(view, "#version-2", "Docker")
      assert has_element?(view, "#version-1", "Version 1")
      assert has_element?(view, "#version-1", "First plan")
      refute has_element?(view, "#version-1", "active")
      # a diff stored without done marks renders as it always has
      refute has_element?(view, "#version-2 li[data-was]")
      refute has_element?(view, "#version-2", "kept in version")
    end

    test "version 2 shows the replan the landing page tells", %{conn: conn} do
      {:ok, landing} = Demo.landing(Date.utc_today())
      {:ok, view, _html} = live(conn, ~p"/progress")

      saved = Format.signed_duration(landing.change.diff["delta_minutes"])
      assert has_element?(view, "#version-2", saved)
      assert has_element?(view, "#version-2", "Docker")
    end

    test "lists the versions newest first", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      ids =
        view
        |> element("#versions")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("li[id^=version-]")
        |> LazyHTML.attribute("id")

      assert ids == ["version-2", "version-1"]
    end

    test "lists the done steps and the stats", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(view, "#progress-stats")
      assert has_element?(view, "#done-steps")

      assert view
             |> element("#done-steps")
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("li")
             |> Enum.count() == 2
    end
  end

  test "the versions intro says done steps carry over only within the same field", %{
    conn: conn,
    scope: scope
  } do
    path_fixture(scope, Date.utc_today())
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(
             view,
             "#versions-intro",
             "Done steps carry over when you change goals within the same field."
           )
  end

  test "a version without a goal change stays a first plan", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#version-1", "active")
    assert has_element?(view, "#version-1", "First plan")
    assert has_element?(view, "#no-done-steps", "Nothing done yet.")
  end

  test "a skill map that drops done steps tags them, and Done so far starts over", %{
    conn: conn,
    scope: scope
  } do
    today = Date.utc_today()
    path = path_fixture(scope, today)
    [first, second | _] = Enum.filter(path.steps, &(&1.status == :pending))
    {:ok, _} = Paths.complete_step(scope, first.id)

    pack = %Pack{
      title: "Sourdough baking",
      skills: [%Pack.Skill{id: "row-1", name: "Shaping a loaf", level: 1, hours: 2}]
    }

    {:ok, _goal} = Profiles.adopt_pack(scope, pack)
    {:ok, _path} = Paths.generate(scope, today)
    replan_coach_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#version-2 li[data-was=done]", first.name)
    assert has_element?(view, "#version-2 li[data-was=done]", "done, kept in version 1")
    assert has_element?(view, "#version-2 li:not([data-was])", second.name)
    refute has_element?(view, "#version-2 li:not([data-was])", "kept in version")
    assert has_element?(view, "#no-done-steps", "Nothing done on this goal yet.")
  end

  test "without a profile it shows an empty state", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#no-profile")
    refute has_element?(view, "#versions")
  end

  test "without a goal it shows an empty state", %{conn: conn, scope: scope} do
    profile_fixture(scope)
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#no-goal")
  end
end
