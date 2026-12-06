defmodule UformWeb.UserLive.AuthLayoutTest do
  @moduledoc """
  The Hallmark pass on the log-in, sign-up and confirmation screens (M3.5,
  D9): one primary action a screen, the sign-up action labelled "Sign up"
  (ruling R1), and the bar's own link marked current.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.AccountsFixtures

  alias Uform.Accounts

  defp primaries(view), do: view |> render() |> count("main .bg-primary")

  defp count(html, selector),
    do: html |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> Enum.count()

  describe "log in" do
    test "the email link is the one primary; the password form is secondary", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/log-in")

      assert has_element?(view, "#login_form_magic #log-in-magic.bg-primary")
      refute has_element?(view, "#login_form_password .bg-primary")
      assert primaries(view) == 1

      assert has_element?(
               view,
               "#password-login h2 #password-login-toggle",
               "Use a password instead"
             )
    end

    test "the bar marks its own Log in link as the current page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/log-in")

      assert has_element?(view, ~s|#log-in-link[aria-current="page"]|)
      refute has_element?(view, ~s|#sign-up-link[aria-current="page"]|)
    end
  end

  describe "sign up" do
    test "heads and submits as Sign up, the one primary", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/register")

      assert has_element?(view, "main h1", "Sign up")
      assert has_element?(view, "#registration_form #sign-up-submit.bg-primary", "Sign up")
      refute render(view) =~ "Create an account"
      assert primaries(view) == 1
      assert has_element?(view, ~s|#sign-up-link[aria-current="page"]|)
    end
  end

  describe "confirmation" do
    test "heads with the page title and keeps one primary", %{conn: conn} do
      user = unconfirmed_user_fixture()
      token = extract_user_token(&Accounts.deliver_login_instructions(user, &1))

      {:ok, view, _html} = live(conn, ~p"/users/log-in/#{token}")

      assert has_element?(view, "main h1", "Confirm your account")
      assert has_element?(view, "#confirm-remember.bg-primary")
      assert primaries(view) == 1
    end
  end
end
