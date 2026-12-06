defmodule UformWeb.TodayReviewTest do
  @moduledoc """
  Today after the UI review (M3.5, D9): focus follows Mark done, Skip and
  Undo, and each outcome is announced once (Undo reads a notice it carries,
  `#notice-live` any other); a missed day's notice sits under its own
  button, which keeps acting and never looks disabled, while the line
  above it says yesterday is marked, after a reload too; Skip's notice is
  not the done tone; the status line leaves the finish date to the meter;
  and the loading header keeps its line.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.{Demo, Paths}
  alias UformWeb.{Format, PlanText}

  setup :register_and_log_in_user

  describe "with the demo path" do
    setup %{scope: scope} do
      {:ok, _path} = Demo.seed(scope, Date.utc_today())
      coach_notes_fixture(scope)
      :ok
    end

    test "Mark done moves focus to Undo, and Undo moves it back to Mark done", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#mark-done") |> render_click()
      assert_push_event(view, "focus", %{to: "#undo"})
      # focus lands on Undo, so the outcome is read with it, and only there:
      # the notice isn't a live region and the page's live region stays quiet
      assert has_element?(view, "#undo[aria-describedby=notice-text]")
      assert has_element?(view, "#notice #notice-text", "Marked")
      refute has_element?(view, "#notice[role]")
      assert live_text(view) == ""

      view |> element("#undo") |> render_click()
      assert_push_event(view, "focus", %{to: "#mark-done"})
      # no Undo to carry it now, so the live region says it
      assert has_element?(view, "#notice-live[role=status]", "Undone.")
    end

    test "Skip moves focus to Undo, in the info tone rather than done's", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#skip-step") |> render_click()

      assert_push_event(view, "focus", %{to: "#undo"})
      assert has_element?(view, "#notice[data-kind=info]", "Skipped")
      assert has_element?(view, "#undo[aria-describedby=notice-text]")
    end

    test "logging time keeps focus where it is, and the live region says it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")
      # the region is on the page, empty, before anything fills it
      assert has_element?(view, "#notice-live[role=status]")
      refute has_element?(view, "#notice-live", "Logged")

      view |> element("#log-session") |> render_click()

      refute_push_event(view, "focus", _payload)
      assert has_element?(view, "#notice-live", "Logged")
      refute has_element?(view, "#notice[role]")
    end

    test "the demo's missed yesterday is said by the line, not a disabled look", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#missed > p", "Yesterday is marked as missed")
      refute has_element?(view, "#missed-yesterday[aria-disabled]")
      refute has_element?(view, "#missed-yesterday[disabled]")
    end
  end

  test "a missed day's notice follows its button, which keeps acting", %{
    conn: conn,
    scope: scope
  } do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)
    {:ok, view, _html} = live(conn, ~p"/today")

    view |> element("#missed-yesterday") |> render_click()

    assert has_element?(view, "#session > #missed + #notice", "Marked yesterday as missed.")
    assert has_element?(view, "#notice-live", "Marked yesterday as missed.")
    # the line says it's marked; the button doesn't pretend to be disabled
    assert has_element?(view, "#missed > p", "Yesterday is marked as missed")
    refute has_element?(view, "#missed-yesterday[aria-disabled]")
    refute has_element?(view, "#missed-yesterday[disabled]")
    # a second press records nothing new and says where the plan stands
    view |> element("#missed-yesterday") |> render_click()
    assert has_element?(view, "#session > #missed + #notice", "Marked yesterday as missed.")

    # the state is the data's, not the visit's: a reload keeps it
    {:ok, view, _html} = live(conn, ~p"/today")
    assert has_element?(view, "#missed > p", "Yesterday is marked as missed")
    refute has_element?(view, "#notice")
    assert Paths.missed_on?(scope, Date.add(Date.utc_today(), -1))
  end

  test "the missed-day line says what is true today", %{conn: conn, scope: scope} do
    today = midweek_today()
    {:ok, _path} = Demo.seed(scope, today)
    coach_notes_fixture(scope)

    {:ok, view, _html} =
      conn |> put_connect_params(%{"today" => Date.to_iso8601(today)}) |> live(~p"/today")

    # the demo marked yesterday, in this week
    assert has_element?(
             view,
             "#missed-week",
             "Yesterday is marked as missed (1 missed day this week)."
           )

    refute has_element?(view, "#missed-week", "rescheduled from today")
  end

  test "a missed day this week that isn't yesterday says the plan moved", %{
    conn: conn,
    scope: scope
  } do
    today = Date.utc_today()
    path_fixture(scope, today)
    coach_notes_fixture(scope)
    {:ok, _session} = Paths.log_missed(scope, today)

    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#missed-week", "1 missed day this week; the plan moved to fit it.")
  end

  # What the page's live region holds.
  defp live_text(view) do
    view
    |> element("#notice-live")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.trim()
  end

  # A "today" within a day of UTC's (the connect param allows no more) that
  # isn't a Monday, so the demo's missed yesterday falls in the same week.
  defp midweek_today do
    today = Date.utc_today()
    if Date.day_of_week(today) == 1, do: Date.add(today, 1), else: today
  end

  test "within the deadline the status line counts the spare days, not the date", %{
    conn: conn,
    scope: scope
  } do
    today = Date.utc_today()
    profile_fixture(scope, %{"deadline" => Date.to_iso8601(Date.add(today, 3650))})
    goal_fixture(scope)
    {:ok, _path} = Paths.generate(scope, today)
    coach_notes_fixture(scope)
    {:ok, progress} = Paths.progress(scope, today)

    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#today-status", "days to spare")
    refute has_element?(view, "#today-status", Format.date(PlanText.finish_on(progress), today))
  end

  test "the loading header keeps the status line's place", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)

    html = conn |> get(~p"/today") |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.query(document, "main header p .skeleton") |> Enum.count() == 1
    assert LazyHTML.query(document, "#today-loading") |> Enum.count() == 1
  end
end
