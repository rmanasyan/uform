defmodule UformWeb.PageWidthTest do
  @moduledoc """
  One column for the bar and every page (D9, day 3): the wordmark, the tabs
  and the page edge never move between pages, signed in or out. From `lg`
  a screen with a leading object splits into a main column and a side
  column (`Layouts.split/1`); its loading state is split the same way, so
  nothing jumps when the data arrives.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Demo

  setup :register_and_log_in_user

  setup %{scope: scope} do
    {:ok, _path} = Demo.seed(scope, Date.utc_today())
    # saved notes and a saved replan explanation, so Today and Progress
    # don't ask the (mocked) coach for them
    coach_notes_fixture(scope)
    replan_coach_fixture(scope)
    :ok
  end

  # The disconnected render: what shows before the socket connects.
  defp doc(conn, path), do: conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

  defp has?(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.any?()

  defp bar(doc),
    do: doc |> LazyHTML.query("header:has(#home-link) > div") |> LazyHTML.attribute("class")

  describe "the shell" do
    test "the bar and the page keep one column on the landing page and every tab", %{
      conn: conn
    } do
      paths = [
        ~p"/",
        ~p"/today",
        ~p"/path",
        ~p"/gaps",
        ~p"/progress",
        ~p"/profile",
        ~p"/domain",
        ~p"/users/settings"
      ]

      bars =
        for path <- paths do
          doc = doc(conn, path)
          [bar] = bar(doc)
          [main] = doc |> LazyHTML.query("main") |> LazyHTML.attribute("class")

          assert bar =~ "max-w-5xl", "the bar on #{path}"
          assert main =~ "max-w-5xl", "the page on #{path}"
          bar
        end

      assert [_] = Enum.uniq(bars)
    end

    test "below lg an app screen holds to its old width; the landing page doesn't", %{
      conn: conn
    } do
      page = fn path ->
        conn |> doc(path) |> LazyHTML.query("main > #page") |> LazyHTML.attribute("class")
      end

      for path <- [~p"/today", ~p"/path", ~p"/gaps", ~p"/progress", ~p"/profile"] do
        assert page.(path) == ["max-lg:max-w-3xl"], "the page on #{path}"
      end

      # the skill map is laid out for one reading column at every width
      assert page.(~p"/domain") == ["max-w-3xl"]

      assert page.(~p"/") == [""]
      assert page.(~p"/users/settings") == ["max-w-xl"]
    end

    # signed in for the tab, a fresh conn for the signed-out pages
    test "signed out, Log in and Sign up keep the column of a tab", %{conn: conn} do
      tab = conn |> doc(~p"/today") |> bar()

      for path <- [~p"/users/log-in", ~p"/users/register"] do
        assert build_conn() |> doc(path) |> bar() == tab
      end
    end
  end

  describe "the split screens" do
    test "Today puts the session in the main column and your path beside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#today-split-main > #session")
      assert has_element?(view, "#today-split-aside > #standing")
      assert conn |> doc(~p"/today") |> has?("#today-loading #today-loading-split-aside")
    end

    test "Path leads with its steps, the pace and the export beside them", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/path")

      assert has_element?(view, "#path-split-main > #steps-section + #skipped")
      assert has_element?(view, "#path-split-aside > #plan-fit + #export")
      assert conn |> doc(~p"/path") |> has?("#path-loading #path-loading-split-aside")
    end

    test "Gaps lists what to learn, with what's left out beside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "#gaps-split-main > #to-learn")
      assert has_element?(view, "#gaps-split-aside > #left-out")
      assert conn |> doc(~p"/gaps") |> has?("#gaps-loading #gaps-loading-split-aside")
    end

    test "Progress sets done steps and versions side by side under the figures", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(
               view,
               "#progress-stats + #progress-columns > #done-section + #versions-section"
             )

      assert conn |> doc(~p"/progress") |> has?("#progress-loading #progress-columns-loading")
    end
  end
end
