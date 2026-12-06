defmodule UformWeb.GapsFlashTest do
  @moduledoc """
  The add sheet's error toast belongs to its forms (M3.5 fix wave, q1): a
  successful add after a failed one clears it, and so does closing or
  reopening the sheet.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  setup :register_and_log_in_user

  setup %{scope: scope} do
    %{path: path_fixture(scope, Date.utc_today())}
  end

  defp fail_custom_add(view) do
    view |> element("#add-skill") |> render_click()

    view
    |> form("#custom-skill-form", %{"custom_skill" => %{"name" => ""}})
    |> render_submit()

    assert has_element?(view, "#flash-error", "Couldn't add your skill.")
  end

  test "a successful add after a failed one clears the error", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")
    fail_custom_add(view)

    view
    |> form("#custom-skill-form", %{"custom_skill" => %{"name" => "Ash Framework"}})
    |> render_submit()

    refute has_element?(view, "#flash-error")
    assert has_element?(view, "#flash-info", "Added Ash Framework.")
  end

  test "closing the sheet after a failed add clears the error", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")
    fail_custom_add(view)

    render_click(view, "close_add", %{})

    refute has_element?(view, "#add-skill-sheet")
    refute has_element?(view, "#flash-error")
  end
end
