defmodule UformWeb.DemoController do
  use UformWeb, :controller

  alias Uform.Accounts
  alias Uform.Accounts.Scope
  alias Uform.Demo
  alias UformWeb.UserAuth

  @doc """
  "Try the demo": creates a guest seeded with persona Alex and logs it in
  with a remember-me cookie, so closing the browser does not lose the demo.
  A visitor who is already logged in (a guest or a real account) is sent
  home without creating anything.
  """
  def create(%{assigns: %{current_scope: %Scope{user: %Accounts.User{}}}} = conn, _params) do
    redirect(conn, to: ~p"/")
  end

  def create(conn, _params) do
    with {:ok, guest} <- Accounts.create_guest(),
         {:ok, _path} <- Demo.seed(Scope.for_user(guest), Date.utc_today()) do
      UserAuth.log_in_user(conn, guest, %{"remember_me" => "true"})
    else
      _ ->
        conn
        |> put_flash(:error, "Could not start the demo. Please try again.")
        |> redirect(to: ~p"/")
    end
  end
end
