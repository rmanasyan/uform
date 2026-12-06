defmodule UformWeb.ClientIp do
  @moduledoc """
  The visitor's address, as far as it can be trusted.

  Behind `n` proxies (`config :uform, :proxy_hops, n`) each one appends the
  address it saw to `X-Forwarded-For`, so the n-th entry from the right is the
  one our own proxy recorded. Anything left of it is client-supplied and may be
  forged. With no hops configured, or when the header is too short or not an
  address, the socket's `remote_ip` is used.
  """

  import Plug.Conn, only: [get_req_header: 2]

  @doc "The client's address as a string."
  @spec get(Plug.Conn.t()) :: String.t()
  def get(%Plug.Conn{remote_ip: remote_ip} = conn) do
    case forwarded(conn, hops()) do
      nil -> format(remote_ip)
      address -> address
    end
  end

  defp hops, do: Application.get_env(:uform, :proxy_hops, 0)

  defp forwarded(conn, hops) when is_integer(hops) and hops > 0 do
    entries =
      conn
      |> get_req_header("x-forwarded-for")
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&String.trim/1)

    with true <- length(entries) >= hops,
         {:ok, ip} <- entries |> Enum.at(-hops) |> to_charlist() |> :inet.parse_strict_address() do
      format(ip)
    else
      _ -> nil
    end
  end

  defp forwarded(_conn, _hops), do: nil

  defp format(ip), do: ip |> :inet.ntoa() |> to_string()
end
