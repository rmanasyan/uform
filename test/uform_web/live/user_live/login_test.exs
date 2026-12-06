defmodule UformWeb.UserLive.LoginTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.AccountsFixtures

  describe "login page" do
    test "renders login page", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/log-in")

      assert html =~ "Log in"
      assert html =~ "Sign up"
      assert html =~ "Log in with email"
    end

    test "has a page title and no arrows on its buttons", %{conn: conn} do
      {:ok, lv, html} = live(conn, ~p"/users/log-in")

      assert page_title(lv) =~ "Log in"
      refute html =~ "→"
    end

    test "offers the demo to a visitor without an account", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      assert has_element?(lv, "#log-in-demo-form[action='/demo'][method='post'] #log-in-try-demo")
      assert has_element?(lv, "#log-in-demo-form input[name='today'][data-local-date]")
    end

    test "sends a signed-in guest to settings, where an email keeps their progress", %{
      conn: conn
    } do
      {:ok, guest} = Uform.Accounts.create_guest()

      assert {:error, {:redirect, %{to: "/users/settings"} = redirect}} =
               conn |> log_in_user(guest) |> live(~p"/users/log-in")

      # Settings' own lede tells a guest to add an email; no toast repeats it
      assert Map.get(redirect, :flash, %{}) == %{}
    end
  end

  describe "user login - magic link" do
    test "sends magic link email when user exists", %{conn: conn} do
      user = user_fixture()

      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, _lv, html} =
        form(lv, "#login_form_magic", user: %{email: user.email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If that address has an account"

      assert Uform.Repo.get_by!(Uform.Accounts.UserToken, user_id: user.id).context ==
               "login"
    end

    test "does not disclose if user is registered", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, _lv, html} =
        form(lv, "#login_form_magic", user: %{email: "idonotexist@example.com"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If that address has an account"
    end
  end

  describe "user login - password" do
    test "redirects if user logs in with valid credentials", %{conn: conn} do
      user = user_fixture() |> set_password()

      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      form =
        form(lv, "#login_form_password",
          user: %{email: user.email, password: valid_user_password(), remember_me: true}
        )

      conn = submit_form(form, conn)

      assert redirected_to(conn) == ~p"/today"
    end

    test "redirects to login page with a flash error if credentials are invalid", %{
      conn: conn
    } do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      form =
        form(lv, "#login_form_password", user: %{email: "test@email.com", password: "123456"})

      render_submit(form, %{user: %{remember_me: true}})

      conn = follow_trigger_action(form, conn)

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "That email and password don't match."

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "login navigation" do
    test "redirects to registration page when the Register button is clicked", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, register_live, _html} =
        lv
        |> element("main a", "Sign up")
        |> render_click()
        |> follow_redirect(conn, ~p"/users/register")

      assert has_element?(register_live, "#registration_form")
    end
  end

  describe "re-authentication (sudo mode)" do
    setup %{conn: conn} do
      user = user_fixture()
      %{user: user, conn: log_in_user(conn, user)}
    end

    test "shows login page with email filled in", %{conn: conn, user: user} do
      {:ok, lv, html} = live(conn, ~p"/users/log-in")

      refute has_element?(lv, "#log-in-demo")

      assert html =~ "Log in again to change your email or password."
      refute has_element?(lv, "#to-register")
      assert html =~ "Log in with email"

      assert html =~
               ~s(<input type="email" name="user[email]" id="login_form_magic_email" value="#{user.email}")
    end
  end
end
