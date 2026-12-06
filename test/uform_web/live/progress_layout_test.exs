defmodule UformWeb.ProgressLayoutTest do
  @moduledoc """
  The Hallmark pass on Progress (M3.5, D9): three figures as readings in a
  term list, the done steps as a ledger, and the versions as a trail on one
  spine with each replan's diff in plus and minus rows.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Demo

  setup :register_and_log_in_user

  defp sr_text(view, selector) do
    view
    |> element(selector)
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(".sr-only")
    |> Enum.map(&LazyHTML.text/1)
  end

  # The demo replans once: version 2 drops Docker, as the landing page shows.
  describe "with the demo path" do
    setup %{scope: scope} do
      {:ok, _path} = Demo.seed(scope, Date.utc_today())
      # a stored explanation keeps these tests from starting a model call
      replan_coach_fixture(scope)
    end

    test "the figures are labelled terms with readings in the measured face", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(view, "dl#progress-stats #stat-done dt", "Steps done")
      assert has_element?(view, "#stat-done dd [data-reading]")
      assert has_element?(view, "#stat-done [role=progressbar]")
      assert has_element?(view, "#stat-left dt", "To go")
      assert has_element?(view, "#stat-left dd [data-reading]", " h")
      assert has_element?(view, "#stat-finish dt", "Finish")
      assert has_element?(view, "#stat-finish dd", "Steady pace")
    end

    test "a done row names the level it reached, its study and the day", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(view, "#done-steps li .hero-arrow-long-right-mini")
      assert has_element?(view, "#done-steps li", "of study")
      assert "Done on" in sr_text(view, "#done-steps li:first-child")
    end

    test "the active version is the cool point and its diff reads as a diff", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(view, "#version-2 .bg-cool")
      refute has_element?(view, "#version-1 .bg-cool")
      assert has_element?(view, "#version-2 .bg-cool-soft", "active")
      # the removed row: the danger tint and a minus sign
      assert has_element?(view, "#version-2 li.bg-danger-soft", "Docker")
      assert has_element?(view, "#version-2 li.bg-danger-soft [aria-hidden]", "−")
      # the change in hours is a reading, not a chip
      refute has_element?(view, "#version-2 .hero-clock-mini")
      assert has_element?(view, "#version-2 p [data-reading]", " h")
    end
  end

  test "without a done step, the empty ledger links to Today", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    {:ok, view, _html} = live(conn, ~p"/progress")

    assert has_element?(view, "#no-done-steps", "Nothing done yet.")
    assert has_element?(view, ~s|#no-done-steps a#open-today[href="/today"]|)
  end
end
