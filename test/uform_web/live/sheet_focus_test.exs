defmodule UformWeb.SheetFocusTest do
  @moduledoc """
  Sheets and focus (M3.5 fix wave, S7 and S8): a sheet remembers focus once,
  in show_sheet/2, so the controls that open one don't push it again, and
  closing returns focus to them; a confirmation's actions sit inside the
  sheet's content, so its first action, the safe one, takes focus.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  setup :register_and_log_in_user

  setup %{scope: scope} do
    %{path: path_fixture(scope, Date.utc_today())}
  end

  defp ops(view, selector, attr) do
    [json] =
      view
      |> element(selector)
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute(attr)

    Enum.map(Jason.decode!(json), fn [op, _args] -> op end)
  end

  test "the controls that open a sheet leave remembering focus to the sheet", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    # SQL is a prerequisite, so removing it asks first in a sheet
    for selector <- ["#add-skill", "#remove-sql"] do
      ops = ops(view, selector, "phx-click")
      refute "push_focus" in ops
      assert "focus" in ops
    end
  end

  test "a confirmation focuses its safe action first and returns focus on close", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/gaps")
    view |> element("#remove-sql") |> render_click()

    # the first control of the content, where show_sheet focuses
    assert has_element?(view, "#confirm-remove-content > div:last-child > #cancel-remove")
    assert "push_focus" in ops(view, "#confirm-remove", "phx-mounted")
    assert "pop_focus" in ops(view, "#confirm-remove", "phx-remove")

    # Keep it runs the sheet's cancel, which tells the server to close it
    render_click(view, "cancel_remove", %{})
    refute has_element?(view, "#confirm-remove")
  end
end
