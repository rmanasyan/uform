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

  defp doc(conn, path), do: conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

  defp class(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.attribute("class")

  describe "signed in" do
    setup :register_and_log_in_user

    setup %{scope: scope} do
      {:ok, _path} = Demo.seed(scope, Date.utc_today())
      # saved notes and a saved replan explanation, so Today and Progress
      # don't ask the (mocked) coach for them
      coach_notes_fixture(scope)
      replan_coach_fixture(scope)
      :ok
    end

    test "the bar and the page keep one column on the landing page and every tab", %{
      conn: conn
    } do
      paths = [~p"/", ~p"/today", ~p"/path", ~p"/gaps", ~p"/progress", ~p"/profile"]

      bars =
        for path <- paths ++ [~p"/users/settings"] do
          doc = doc(conn, path)
          [bar] = class(doc, "header:has(#home-link) > div")
          [main] = class(doc, "main")

          assert bar =~ "max-w-5xl", "the bar on #{path}"
          assert main =~ "max-w-5xl", "the page on #{path}"
          bar
        end

      assert bars |> Enum.uniq() |> length() == 1
    end

    test "Today puts the session in the main column and your path beside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "[data-split-main] > #session")
      assert has_element?(view, "[data-split-aside] > #standing")
    end

    test "Today's loading state is split the same way", %{conn: conn} do
      doc = doc(conn, ~p"/today")

      assert class(doc, "#today-loading [data-split-main]") != []
      assert class(doc, "#today-loading [data-split-aside]") != []
    end

    test "Path leads with its steps, the pace and the export beside them", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/path")

      assert has_element?(view, "[data-split-main] > section:has(#steps-title) + #skipped")
      assert has_element?(view, "[data-split-aside] > #plan-fit + #export")
    end

    test "Path's loading state is split the same way", %{conn: conn} do
      doc = doc(conn, ~p"/path")

      assert class(doc, "#path-loading [data-split-main]") != []
      assert class(doc, "#path-loading [data-split-aside]") != []
    end

    test "Gaps lists what to learn, with what's left out beside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "[data-split-main] > #to-learn")
      assert has_element?(view, "[data-split-aside] > #left-out")
      assert class(doc(conn, ~p"/gaps"), "#gaps-loading [data-split-aside]") != []
    end

    test "Progress sets done steps and versions side by side under the figures", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/progress")

      assert has_element?(
               view,
               "#progress-stats + #progress-columns > #done-section + #versions-section"
             )

      assert class(doc(conn, ~p"/progress"), "#progress-loading #progress-columns-loading") != []
    end

    test "signed out, Log in and Sign up keep the column of a tab", %{conn: conn} do
      [tab] = conn |> doc(~p"/today") |> class("header:has(#home-link) > div")

      for path <- [~p"/users/log-in", ~p"/users/register"] do
        assert build_conn() |> doc(path) |> class("header:has(#home-link) > div") == [tab]
      end
    end
  end
end
