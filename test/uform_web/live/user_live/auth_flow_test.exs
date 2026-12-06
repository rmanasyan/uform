defmodule UformWeb.UserLive.AuthFlowTest do
  @moduledoc """
  What the auth and settings screens do after an action (M3.5 review, D9):
  a sent link and a failed password show inline by their form, not as a
  floating toast; the password form waits behind a disclosure; focus
  starts where the next step is; the forms leave validation to the app.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.AccountsFixtures

  describe "a sent link" do
    test "after Sign up, Log in says so by the form, with the email filled in", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/register")
      email = unique_user_email()

      {:ok, login, _html} =
        lv
        |> form("#registration_form", user: valid_user_attributes(email: email))
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert has_element?(login, "#link-sent", "uform sent a link to #{email}.")
      assert has_element?(login, "#link-sent", "Open the link on this device")
      refute has_element?(login, "#flash-info")
      assert has_element?(login, ~s|#login_form_magic_email[value="#{email}"]|)
    end

    test "after Log in with email, the note shows and the field keeps the email",
         %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, login, _html} =
        lv
        |> form("#login_form_magic", user: %{email: user.email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert has_element?(login, "#link-sent", "If that address has an account")
      refute has_element?(login, "#flash-info")
      assert has_element?(login, ~s|#login_form_magic_email[value="#{user.email}"]|)
    end
  end

  describe "the password form" do
    test "waits behind a closed disclosure", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      assert has_element?(
               lv,
               ~s|#password-login-toggle[aria-expanded="false"][aria-controls="password-login-body"]|
             )

      assert has_element?(lv, "#password-login-body.hidden #login_form_password")
      # focus starts on the email for the link
      assert has_element?(lv, "#login_form_magic_email[phx-mounted]")
      refute has_element?(lv, "#user_password[phx-mounted]")
    end

    test "a wrong password errs under the Password field, which takes focus", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      form =
        form(lv, "#login_form_password", user: %{email: "nobody@example.com", password: "nope"})

      render_submit(form, %{user: %{remember_me: true}})
      conn = follow_trigger_action(form, conn)
      assert redirected_to(conn) == ~p"/users/log-in"

      {:ok, login, _html} = conn |> recycle() |> live(~p"/users/log-in")

      assert has_element?(login, ~s|#password-login-toggle[aria-expanded="true"]|)
      refute has_element?(login, "#password-login-body.hidden")

      assert has_element?(
               login,
               ~s|#user_password[aria-invalid="true"][aria-describedby="user_password-error-0"]|
             )

      assert has_element?(login, "#user_password-error-0", "That email and password don't match.")
      assert has_element?(login, "#user_password[phx-mounted]")
      refute has_element?(login, "#login_form_magic_email[phx-mounted]")
      refute has_element?(login, "#flash-error")
      assert has_element?(login, ~s|#login_form_password_email[value="nobody@example.com"]|)
    end
  end

  describe "reauthenticating" do
    test "without a password, focus starts on the link button", %{conn: conn} do
      {:ok, lv, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/log-in")

      assert has_element?(lv, "#log-in-magic[phx-mounted]")
      refute has_element?(lv, "#login_form_magic_email[phx-mounted]")
      assert has_element?(lv, "#password-login-body.hidden")
    end

    test "with a password, the password form is open and focused", %{conn: conn} do
      user = user_fixture() |> set_password()
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/log-in")

      refute has_element?(lv, "#password-login-body.hidden")
      assert has_element?(lv, "#user_password[phx-mounted]")
    end
  end

  describe "validation is the app's" do
    test "sign up and settings forms skip the browser's bubbles and wait for blur",
         %{conn: conn} do
      {:ok, register, _html} = live(conn, ~p"/users/register")
      assert has_element?(register, "#registration_form[novalidate]")
      assert has_element?(register, ~s|#user_email[phx-debounce="blur"]|)

      {:ok, settings, _html} =
        build_conn() |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      assert has_element?(settings, "#email_form[novalidate]")
      assert has_element?(settings, "#password_form[novalidate]")
      assert has_element?(settings, ~s|#email_form input[type=email][phx-debounce="blur"]|)
    end
  end

  describe "settings" do
    test "marks the account menu's Settings row and labels the email by its head",
         %{conn: conn} do
      {:ok, lv, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      assert has_element?(lv, ~s|#settings-link[aria-current="page"]|)
      assert has_element?(lv, ~s|#email_form input[type=email][aria-labelledby="email-title"]|)
    end
  end

  describe "confirmation" do
    test "holds its buttons to the form column", %{conn: conn} do
      user = unconfirmed_user_fixture()
      token = extract_user_token(&Uform.Accounts.deliver_login_instructions(user, &1))

      {:ok, lv, _html} = live(conn, ~p"/users/log-in/#{token}")

      assert has_element?(lv, "main .max-w-sm #confirmation_form #confirm-remember")
    end
  end
end
