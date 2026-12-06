defmodule UformWeb.FinishReviewTest do
  @moduledoc """
  The Hallmark finish review's fixes (M3.5 fix wave, Group D): the landing
  week draws a missed day and says what it moves, the bento head covers its
  four panels, the per-row bars share one scale, Today's missed-day line
  comes before its button, the signed-out bar keeps one column, Path's
  disclosures name their step and Gaps' covered group drops its echo.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Demo
  alias UformWeb.{Format, UformComponents}

  defp doc(conn, path), do: conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

  defp text(doc, selector),
    do: doc |> LazyHTML.query(selector) |> LazyHTML.text() |> String.split() |> Enum.join(" ")

  describe "the landing page" do
    test "the week strikes the next study day and says how far the finish moves", %{conn: conn} do
      {:ok, %{week: %{missed: missed}}} = Demo.landing(Date.utc_today())
      doc = doc(conn, ~p"/")

      assert text(doc, "#bento-missed") =~
               "Miss #{Calendar.strftime(missed.on, "%A")} and you finish"

      assert text(doc, "#bento-missed") =~ Format.days(missed.shift_days)
      assert missed.shift_days > 0
      assert text(doc, "#bento-week") =~ "#{Format.weekday(Date.day_of_week(missed.on))}, missed"
    end

    test "the week's finish dates are the planner's, with and without the miss", %{conn: conn} do
      today = Date.utc_today()
      {:ok, %{week: week}} = Demo.landing(today)
      {:ok, outcome} = Demo.plan(today)
      {:ok, steady} = outcome.paces.steady

      # the plan's own finish, and the miss's: a later date the planner gave
      assert week.finish_on == steady.finish_on
      assert Date.diff(week.missed.finish_on, week.finish_on) == week.missed.shift_days
      assert Date.compare(week.missed.finish_on, week.finish_on) == :gt

      doc = doc(conn, ~p"/")
      plain = doc |> LazyHTML.query("#bento-finish .sr-only") |> Enum.map(&LazyHTML.text/1)

      assert plain == [
               Format.date(week.finish_on, today),
               Format.date(week.missed.finish_on, week.finish_on)
             ]

      assert text(doc, "#bento-finish") =~
               "with #{Calendar.strftime(week.missed.on, "%A")} missed"
    end

    test "the missed day stays a study day, its sessions drawn empty", %{conn: conn} do
      {:ok, %{week: week}} = Demo.landing(Date.utc_today())
      doc = doc(conn, ~p"/")
      tiles = LazyHTML.query(doc, "#bento-week ol > li")
      missed = Enum.at(tiles, Date.day_of_week(week.missed.on) - 1)

      assert missed |> LazyHTML.text() |> String.contains?(", missed")
      # as many session marks as a studied day, all of them missed
      assert missed |> LazyHTML.query("[data-session=missed]") |> Enum.count() == week.sessions
      assert missed |> LazyHTML.query("[data-session=studied]") |> Enum.empty?()
      # and only that day's
      assert doc |> LazyHTML.query("[data-session=missed]") |> Enum.count() == week.sessions
    end

    test "the bento head covers all four panels, and the goal panel uses its own nouns", %{
      conn: conn
    } do
      doc = doc(conn, ~p"/")

      assert text(doc, "#how-title") == "What uform worked out for Alex."
      assert text(doc, "#bento-goal h3") == "The goal, and what Alex knows"
    end
  end

  test "the signed-out bar keeps the landing page's column on Log in and Sign up", %{
    conn: conn
  } do
    column = fn path ->
      doc(conn, path)
      |> LazyHTML.query("header:has(#home-link) > div")
      |> LazyHTML.attribute("class")
    end

    assert column.(~p"/users/log-in") == column.(~p"/")
    assert column.(~p"/users/register") == column.(~p"/")
  end

  test "estimate_bar/1 with a scale draws its track as its share of the longest" do
    [style] =
      render_component(&UformComponents.estimate_bar/1,
        minutes: 300,
        base_minutes: 300,
        scale_minutes: 600,
        show_label: false
      )
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("[data-track]")
      |> LazyHTML.attribute("style")

    assert style == "width: 50.0%"
    assert UformComponents.bar_scale([{300, 300, 0.0}, {384, 656, 0.35}]) == 656
  end

  describe "signed in" do
    setup :register_and_log_in_user

    setup %{scope: scope} do
      path = path_fixture(scope, Date.utc_today())
      coach_notes_fixture(scope)
      %{path: path}
    end

    test "Today's missed-day line comes before its button and always holds a sentence", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#missed > p#missed-note:first-child", "Missed yesterday?")
      assert has_element?(view, "#missed > #missed-note + #missed-yesterday")

      view |> element("#missed-yesterday") |> render_click()

      assert has_element?(view, "#missed > p:first-child + #missed-yesterday")
    end

    test "each Why this step names its step", %{conn: conn, path: path} do
      {:ok, view, _html} = live(conn, ~p"/path")

      toggles = Enum.filter(path.steps, &has_element?(view, "#step-#{&1.id}-why-toggle"))
      assert toggles != []

      for step <- toggles do
        assert has_element?(view, "#step-#{step.id}-why-toggle", "Why this step: #{step.name}")
      end
    end

    test "Gaps' covered group has no hint that repeats its head", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "#covered #covered-title")
      refute has_element?(view, "#covered", "What you know carries over.")
    end
  end
end
