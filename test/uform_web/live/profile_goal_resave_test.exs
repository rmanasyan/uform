defmodule UformWeb.ProfileGoalResaveTest do
  @moduledoc """
  The recovery flow behind "No path yet" (M3.5 fix wave, B1): with a profile
  and a goal but no path, the goal step's Save is live at rest, and saving
  the same goal plans the path. With a path, Save at rest stays disabled.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Paths

  setup :register_and_log_in_user

  test "with a goal but no path, Save is live at rest and saving plans the path", %{
    conn: conn,
    scope: scope
  } do
    profile_fixture(scope)
    goal_fixture(scope)
    assert Paths.active_path(scope) == nil

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    assert has_element?(view, "#save-row-goal:not([data-unsaved])")
    assert has_element?(view, "#save-goal:not([disabled])")

    view |> form("#goal-form") |> render_submit()

    assert %{version: 1} = Paths.active_path(scope)
    assert render(view) =~ "Saved. Your path is ready."
    assert has_element?(view, "#save-goal[disabled]")
  end

  test "with a path, Save at rest stays disabled", %{conn: conn, scope: scope} do
    path_fixture(scope, ~D[2026-12-07])

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    assert has_element?(view, "#save-goal[disabled]")
  end
end
