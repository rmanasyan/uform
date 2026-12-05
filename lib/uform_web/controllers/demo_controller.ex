defmodule UformWeb.DemoController do
  use UformWeb, :controller

  alias Uform.Accounts
  alias Uform.Accounts.Scope
  alias Uform.Demo
  alias UformWeb.UserAuth

  @doc """
  "Try the demo": creates a guest seeded with persona Alex and logs it in.
  A visitor who is already logged in with a real account is sent home
  without creating anything.
  """
  def create(conn, _params) do
    case conn.assigns.current_scope do
      %Scope{user: %Accounts.User{guest: false}} ->
        redirect(conn, to: ~p"/")

      _ ->
        with {:ok, guest} <- Accounts.create_guest(),
             {:ok, _path} <- Demo.seed(Scope.for_user(guest), Date.utc_today()) do
          UserAuth.log_in_user(conn, guest)
        else
          _ ->
            conn
            |> put_flash(:error, "Could not start the demo. Please try again.")
            |> redirect(to: ~p"/")
        end
    end
  end
end
