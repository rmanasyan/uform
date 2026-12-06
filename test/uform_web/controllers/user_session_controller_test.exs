defmodule UformWeb.UserSessionControllerTest do
  use UformWeb.ConnCase, async: true

  import Uform.AccountsFixtures
  alias Uform.{Accounts, Demo, Paths, Repo}
  alias Uform.Accounts.{Scope, User}

  setup do
    %{unconfirmed_user: unconfirmed_user_fixture(), user: user_fixture()}
  end

  describe "POST /users/log-in - email and password" do
    test "logs the user in", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/today"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.email
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "logs the user in with remember me", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password(),
            "remember_me" => "true"
          }
        })

      assert conn.resp_cookies["_uform_web_user_remember_me"]
      assert redirected_to(conn) == ~p"/today"
    end

    test "logs the user in with return to", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> post(~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password()
          }
        })

      assert redirected_to(conn) == "/foo/bar"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Logged in."
    end

    test "redirects to login page with invalid credentials", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in?mode=password", %{
          "user" => %{"email" => user.email, "password" => "invalid_password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "That email and password don't match."

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "POST /users/log-in - magic link" do
    test "logs the user in", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => token}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/today"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.email
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "confirms unconfirmed user", %{conn: conn, unconfirmed_user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)
      refute user.confirmed_at

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => token},
          "_action" => "confirmed"
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/today"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Email confirmed. You're logged in."

      assert Accounts.get_user!(user.id).confirmed_at

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.email
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "redirects to login page when magic link is invalid", %{conn: conn} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => "invalid"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "That link has expired or was already used. Ask for a new one below."

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "POST /users/update-password" do
    defp password_params do
      password = valid_user_password()
      %{"user" => %{"password" => password, "password_confirmation" => password}}
    end

    test "logs an email user back in with a fresh session", %{conn: conn, user: user} do
      conn = log_in_user(conn, user)
      old_token = get_session(conn, :user_token)

      conn = post(conn, ~p"/users/update-password", password_params())

      assert redirected_to(conn) == ~p"/users/settings"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Password saved."
      new_token = get_session(conn, :user_token)
      assert new_token != old_token
      refute Accounts.get_user_by_session_token(old_token)
      assert {%{id: id}, _} = Accounts.get_user_by_session_token(new_token)
      assert id == user.id
      assert Accounts.get_user_by_email_and_password(user.email, valid_user_password())
    end

    test "a guest cannot set a password and keeps their session and data", %{conn: conn} do
      {:ok, guest} = Accounts.create_guest()
      {:ok, _} = Demo.seed(Scope.for_user(guest), Date.utc_today())
      conn = log_in_user(conn, guest)
      token = get_session(conn, :user_token)

      conn = post(conn, ~p"/users/update-password", password_params())

      assert redirected_to(conn) == ~p"/users/settings"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Add your email first"
      assert get_session(conn, :user_token) == token
      assert {%{id: id}, _} = Accounts.get_user_by_session_token(token)
      assert id == guest.id
      refute Repo.get!(User, guest.id).hashed_password
      assert %{steps: [_ | _]} = Paths.active_path(Scope.for_user(guest))
    end

    test "rejects an invalid password without a crash", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)
        |> post(~p"/users/update-password", %{"user" => %{"password" => "short"}})

      assert redirected_to(conn) == ~p"/users/settings"

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "Couldn't save your password. Try again."

      refute Repo.get!(User, user.id).hashed_password
    end

    test "requires a recent login", %{conn: conn, user: user} do
      old = DateTime.add(DateTime.utc_now(:second), -30, :minute)

      conn =
        conn
        |> log_in_user(user, token_authenticated_at: old)
        |> post(~p"/users/update-password", password_params())

      assert redirected_to(conn) == ~p"/users/log-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Log in again to continue."
      refute Repo.get!(User, user.id).hashed_password
    end
  end

  describe "DELETE /users/log-out" do
    test "logs the user out", %{conn: conn, user: user} do
      conn = conn |> log_in_user(user) |> delete(~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Logged out."
    end

    test "succeeds even if the user is not logged in", %{conn: conn} do
      conn = delete(conn, ~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Logged out."
    end
  end
end
