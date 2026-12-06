defmodule UformWeb.PageWidthTest do
  @moduledoc """
  One column for the bar and every page (D9, day 3): the wordmark, the tabs
  and the page edge never move between pages, signed in or out. From `lg`
  a screen with a leading object splits into a main column and a side
  column (`Layouts.split/1`); its loading state is split the same way, so
  nothing jumps when the data arrives.
  """
  use UformWeb.ConnCase, async: true

  alias Uform.Demo

  defp doc(conn, path), do: conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

  defp class(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.attribute("class")

  describe "signed in" do
    setup :register_and_log_in_user

    setup %{scope: scope} do
      {:ok, _path} = Demo.seed(scope, Date.utc_today())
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

    test "signed out, Log in and Sign up keep the column of a tab", %{conn: conn} do
      [tab] = conn |> doc(~p"/today") |> class("header:has(#home-link) > div")

      for path <- [~p"/users/log-in", ~p"/users/register"] do
        assert build_conn() |> doc(path) |> class("header:has(#home-link) > div") == [tab]
      end
    end
  end
end
