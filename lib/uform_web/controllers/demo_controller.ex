defmodule UformWeb.DemoController do
  use UformWeb, :controller

  require Logger

  alias Uform.Accounts
  alias Uform.Accounts.Scope
  alias Uform.Demo
  alias Uform.RateLimit
  alias UformWeb.{ClientIp, LocalDate, UserAuth}

  @doc """
  "Try the demo": creates a guest seeded with persona Alex and logs it in
  with a remember-me cookie, so closing the browser does not lose the demo.
  A visitor who has started too many demos from one address in an hour is turned
  away with a message (`UformWeb.ClientIp.bucket/1` finds the address behind the
  proxy, and counts an IPv6 /64 as one address).
  The optional `"today"` param is the browser's local date (see `UformWeb.LocalDate`).
  A visitor who is already logged in (a guest or a real account) is sent
  home without creating anything.
  """
  def create(%{assigns: %{current_scope: %Scope{user: %Accounts.User{}}}} = conn, _params) do
    redirect(conn, to: ~p"/")
  end

  def create(conn, params) do
    case RateLimit.check(:demo, ClientIp.bucket(conn)) do
      :ok ->
        start(conn, params)

      :deny ->
        conn
        |> put_flash(:error, "You've started a lot of demos from here. Try again in an hour.")
        |> redirect(to: ~p"/")
    end
  end

  defp start(conn, params) do
    case Demo.start(LocalDate.from_param(params["today"], Date.utc_today())) do
      {:ok, guest} ->
        UserAuth.log_in_user(conn, guest, %{"remember_me" => "true"})

      {:error, reason} ->
        Logger.warning("Could not start the demo: #{inspect(reason)}")

        conn
        |> put_flash(:error, "Couldn't start the demo. Try again.")
        |> redirect(to: ~p"/")
    end
  end
end
