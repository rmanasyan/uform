defmodule UformWeb.ProgressLiveTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Demo
  alias Uform.Paths
  alias Uform.Profiles

  setup :register_and_log_in_user

  describe "with a replanned demo path" do
    setup %{scope: scope} do
      today = Date.utc_today()
      {:ok, _path} = Demo.seed(scope, today)
      {:ok, _goal_skill} = Profiles.exclude_goal_skill(scope, "docker")
      {:ok, _path} = Paths.generate(scope, today)
      :ok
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

  test "a version without a goal change stays a first plan", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#version-1", "active")
    assert has_element?(view, "#version-1", "First plan")
    assert has_element?(view, "#no-done-steps")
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
