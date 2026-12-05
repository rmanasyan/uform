defmodule UformWeb.LocalDate do
  @moduledoc """
  The learner's "today": the browser's local date, not the server's.

  The LiveSocket sends the local ISO date as the connect param `today`;
  `on_mount/4` assigns it as `@today`. Params are untrusted, so a value that
  is not an ISO date within one day of the UTC date (time zones span UTC-12 to
  UTC+14) falls back to the UTC date.
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [connected?: 1, get_connect_params: 1]

  @doc """
  Parses `value` as a local date, or returns `utc_today` when it is not an ISO
  date within one day of `utc_today`.

  ## Examples

      iex> UformWeb.LocalDate.from_param("2026-12-06", ~D[2026-12-05])
      ~D[2026-12-06]

      iex> UformWeb.LocalDate.from_param("2026-12-09", ~D[2026-12-05])
      ~D[2026-12-05]

      iex> UformWeb.LocalDate.from_param(nil, ~D[2026-12-05])
      ~D[2026-12-05]
  """
  @spec from_param(term(), Date.t()) :: Date.t()
  def from_param(value, %Date{} = utc_today) when is_binary(value) do
    with {:ok, date} <- Date.from_iso8601(value),
         true <- abs(Date.diff(date, utc_today)) <= 1 do
      date
    else
      _ -> utc_today
    end
  end

  def from_param(_value, %Date{} = utc_today), do: utc_today

  @doc "LiveView `on_mount` hook that assigns `:today`."
  @spec on_mount(:default, map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    utc_today = Date.utc_today()

    today =
      case connected?(socket) && get_connect_params(socket) do
        %{"today" => value} -> from_param(value, utc_today)
        _ -> utc_today
      end

    {:cont, assign(socket, :today, today)}
  end
end
