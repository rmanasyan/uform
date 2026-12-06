defmodule UformWeb.TodayLayoutTest do
  @moduledoc """
  The Hallmark pass on Today (M3.5, D9): the notice sits under the actions
  it answers, and the path's figures beneath the session are readings.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.{Demo, Paths}

  setup :register_and_log_in_user

  setup %{scope: scope} do
    {:ok, _path} = Demo.seed(scope, Date.utc_today())
    coach_notes_fixture(scope)
    :ok
  end

  describe "Today" do
    test "the notice follows the step's actions and its card inside the session panel", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#log-session") |> render_click()

      assert has_element?(view, "#session > article[aria-current=step] + #session-card + #notice")
    end

    test "after the last step the notice and its Undo stay on screen", %{
      conn: conn,
      scope: scope
    } do
      [_last | others] =
        Paths.active_path(scope).steps |> Enum.filter(&(&1.status == :pending)) |> Enum.reverse()

      for step <- others, do: {:ok, _step} = Paths.complete_step(scope, step.id)

      {:ok, view, _html} = live(conn, ~p"/today")
      view |> element("#mark-done") |> render_click()

      assert has_element?(view, "#path-complete + #notice #undo")
      assert has_element?(view, "#notice", "That was the last step.")
    end

    test "the next step's hours and the steps done are readings", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#next-up [data-reading]", " h")
      assert has_element?(view, "#steps-done [data-reading]", "of")
    end
  end
end
