defmodule UformWeb.UserSessionController do
  use UformWeb, :controller

  alias Uform.Accounts
  alias UformWeb.UserAuth

  def create(conn, %{"_action" => "confirmed"} = params) do
    create(conn, params, "Email confirmed. You're logged in.")
  end

  def create(conn, params) do
    create(conn, params, "Logged in.")
  end

  # magic link login
  defp create(conn, %{"user" => %{"token" => token} = user_params}, info) do
    case Accounts.login_user_by_magic_link(token) do
      {:ok, {user, tokens_to_disconnect}} ->
        UserAuth.disconnect_sessions(tokens_to_disconnect)

        conn
        |> put_flash(:info, info)
        |> UserAuth.log_in_user(user, user_params)

      _ ->
        conn
        |> put_flash(
          :error,
          "That link has expired or was already used. Ask for a new one below."
        )
        |> redirect(to: ~p"/users/log-in")
    end
  end

  # email + password login
  defp create(conn, %{"user" => user_params}, info) do
    %{"email" => email, "password" => password} = user_params

    if user = Accounts.get_user_by_email_and_password(email, password) do
      conn
      |> put_flash(:info, info)
      |> UserAuth.log_in_user(user, user_params)
    else
      # In order to prevent user enumeration attacks, don't disclose whether the email is registered.
      conn
      |> put_flash(:error, "That email and password don't match.")
      |> put_flash(:email, String.slice(email, 0, 160))
      |> redirect(to: ~p"/users/log-in")
    end
  end

  def update_password(conn, %{"user" => user_params}) do
    user = conn.assigns.current_scope.user

    if Accounts.sudo_or_guest?(user) do
      user
      |> Accounts.update_user_password(user_params)
      |> after_password_update(conn)
    else
      conn
      |> put_flash(:error, "Log in again to continue.")
      |> redirect(to: ~p"/users/log-in")
    end
  end

  # Every session token was just expired, so the user gets a fresh one.
  defp after_password_update({:ok, {user, expired_tokens}}, conn) do
    # disconnect all existing LiveViews with old sessions
    UserAuth.disconnect_sessions(expired_tokens)

    conn
    |> put_session(:user_return_to, ~p"/users/settings")
    |> put_flash(:info, "Password saved.")
    |> UserAuth.log_in_user(user)
  end

  defp after_password_update({:error, :guest}, conn) do
    conn
    |> put_flash(:error, "Add your email first to set a password.")
    |> redirect(to: ~p"/users/settings")
  end

  defp after_password_update({:error, %Ecto.Changeset{}}, conn) do
    conn
    |> put_flash(:error, "Couldn't save your password. Try again.")
    |> redirect(to: ~p"/users/settings")
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out.")
    |> UserAuth.log_out_user()
  end
end
