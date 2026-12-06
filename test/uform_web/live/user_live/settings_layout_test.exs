defmodule UformWeb.UserLive.SettingsLayoutTest do
  @moduledoc """
  The Hallmark pass on Settings (M3.5, D9): each form under its own head,
  no primary for a member (no one action leads), and a guest's one action,
  adding an email, as the primary.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.AccountsFixtures

  alias Uform.Accounts

  defp primaries(view),
    do:
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("main .bg-primary")
      |> Enum.count()

  describe "settings" do
    test "a member's two forms are secondary, each under its own head", %{conn: conn} do
      {:ok, view, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      assert has_element?(view, "#email-settings h2", "Email")
      assert has_element?(view, "#password-settings h2", "Password")
      assert has_element?(view, "#update-email", "Change email")
      assert primaries(view) == 0
    end

    test "a guest adds an email, the one primary, and sees why there's no password",
         %{conn: conn} do
      {:ok, guest} = Accounts.create_guest()
      {:ok, view, _html} = conn |> log_in_user(guest) |> live(~p"/users/settings")

      assert has_element?(view, "#update-email.bg-primary", "Add email")
      assert primaries(view) == 1
      assert has_element?(view, "header", "keep your path and progress")
      assert has_element?(view, "#password-settings #guest_password_note")
    end
  end
end
