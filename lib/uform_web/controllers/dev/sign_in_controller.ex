defmodule UformWeb.Dev.SignInController do
  @moduledoc """
  Dev only: signs the browser in as a seeded demo guest and redirects to `to`,
  so screenshots can reach screens behind log-in. The route exists only under
  `dev_routes` (see the router); it is never compiled into prod routing.

      GET /dev/sign-in?to=/gaps&today=2026-12-07
  """
  use UformWeb, :controller

  require Logger

  alias Uform.Accounts.Scope
  alias Uform.Demo
  alias UformWeb.{LocalDate, UserAuth}

  def show(%{assigns: %{current_scope: %Scope{user: user}}} = conn, params) when user != nil do
    redirect(conn, to: safe_to(params["to"]))
  end

  def show(conn, params) do
    case Demo.start(LocalDate.from_param(params["today"], Date.utc_today())) do
      {:ok, guest} ->
        conn
        |> put_session(:user_return_to, safe_to(params["to"]))
        |> UserAuth.log_in_user(guest, %{"remember_me" => "true"})

      {:error, reason} ->
        Logger.warning("Dev sign-in could not start the demo: #{inspect(reason)}")

        conn
        |> put_flash(:error, "Could not start the demo.")
        |> redirect(to: ~p"/")
    end
  end

  # Local paths only: no scheme-relative `//host` or `/\host` (browsers read
  # the backslash as a slash).
  defp safe_to("//" <> _), do: "/today"
  defp safe_to("/\\" <> _), do: "/today"
  defp safe_to("/" <> _ = to), do: to
  defp safe_to(_), do: "/today"
end
