defmodule UformWeb.ShellTest do
  @moduledoc """
  The app shell in `UformWeb.Layouts` (docs/design.md, Page rules): the
  account menu is a disclosure that Escape closes, and a guest confirms in
  a sheet before logging out ends the demo.

  The menu and the sheet run on LiveView JS commands, which LiveViewTest
  doesn't execute, so these tests read the commands each control carries.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Uform.Accounts

  describe "the account menu" do
    setup :register_and_log_in_user

    test "Escape closes the panel and returns focus to its button", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      menu = view |> element("#account-menu") |> render() |> LazyHTML.from_fragment()
      assert LazyHTML.attribute(menu, "phx-key") == ["escape"]

      ops = js_ops(menu, "phx-window-keydown")
      focus = Enum.find_index(ops, &match?(["focus", %{"to" => "#account-menu-button" <> _}], &1))
      hide = Enum.find_index(ops, &match?(["hide", %{"to" => "#account-menu-panel"}], &1))

      collapse =
        Enum.find_index(
          ops,
          &match?(
            ["set_attr", %{"to" => "#account-menu-button", "attr" => ["aria-expanded", "false"]}],
            &1
          )
        )

      assert focus && hide && collapse
      # Focus moves while the button still reads expanded, so the selector matches.
      assert focus < collapse
    end

    test "is a disclosure, not a menu: no aria-haspopup", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(
               view,
               "#account-menu-button[aria-expanded=false][aria-controls=account-menu-panel]"
             )

      refute has_element?(view, "#account-menu-button[aria-haspopup]")
    end

    test "a member logs out from the menu, with no confirmation", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(
               view,
               "#account-menu-panel a#log-out-link[data-method=delete][href='/users/log-out']"
             )

      refute has_element?(view, "#log-out-sheet")
    end
  end

  describe "a guest logging out" do
    setup %{conn: conn} do
      {:ok, guest} = Accounts.create_guest()
      %{conn: log_in_user(conn, guest)}
    end

    test "sees the confirmation sheet before #log-out-link acts", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      # The menu row only opens the sheet: nothing in the menu logs out.
      refute has_element?(view, "#account-menu-panel #log-out-link")
      refute has_element?(view, "#account-menu-panel [data-method=delete]")

      row = view |> element("#account-menu-panel button#end-demo") |> render()
      ops = row |> LazyHTML.from_fragment() |> js_ops("phx-click")

      park = Enum.find_index(ops, &match?(["focus", %{"to" => "#account-menu-button"}], &1))
      remember = Enum.find_index(ops, &match?(["push_focus", %{"to" => ":focus"}], &1))
      show = Enum.find_index(ops, &match?(["show", %{"to" => "#log-out-sheet"}], &1))
      assert Enum.any?(ops, &match?(["hide", %{"to" => "#account-menu-panel"}], &1))

      # Focus parks on the account button, the sheet remembers it, then opens:
      # closing the sheet returns focus to the button.
      assert park && remember && show
      assert park < remember and remember < show

      # The sheet asks first; its danger button is the link that logs out.
      assert has_element?(view, "#log-out-sheet [role=dialog]", "End the demo?")

      assert has_element?(
               view,
               "#log-out-sheet a#log-out-link[data-method=delete][href='/users/log-out']",
               "End the demo"
             )

      # The safe choice comes first, so the sheet's focus lands on it, and it
      # only closes the sheet.
      content = view |> element("#log-out-sheet-content") |> render() |> LazyHTML.from_fragment()
      controls = LazyHTML.query(content, "a, button")
      assert LazyHTML.attribute(controls, "id") == ["keep-demo", "log-out-link"]

      keep = LazyHTML.query(content, "#keep-demo")

      assert js_ops(keep, "phx-click") == [
               ["exec", %{"attr" => "data-cancel", "to" => "#log-out-sheet"}]
             ]
    end
  end

  defp js_ops(node, attribute) do
    [json] = LazyHTML.attribute(node, attribute)
    Jason.decode!(json)
  end
end
