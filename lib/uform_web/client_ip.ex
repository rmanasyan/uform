defmodule UformWeb.ClientIp do
  @moduledoc """
  The visitor's address, as far as it can be trusted.

  Behind `n` proxies (`config :uform, :proxy_hops, n`) each one appends the
  address it saw to `X-Forwarded-For`, so the n-th entry from the right is the
  one our own proxy recorded. Anything left of it is client-supplied and may be
  forged. With no hops configured, or when the header is too short or not an
  address, the socket's `remote_ip` is used.

  A rate limit keys on `bucket/1`, not the address itself: one IPv6 visitor
  usually holds a whole /64, so the bucket is that prefix.
  """

  import Bitwise, only: [band: 2, bsr: 2]
  import Plug.Conn, only: [get_req_header: 2]

  @doc "The client's address as a string."
  @spec get(Plug.Conn.t()) :: String.t()
  def get(%Plug.Conn{} = conn), do: conn |> address() |> format()

  @doc """
  The rate-limit key for the client's address: an IPv4 address as it is,
  and an IPv6 address as its /64 prefix (`"2001:db8:1:2::/64"`), so rotating
  through the addresses one subscriber holds stays one bucket. An
  IPv4-mapped IPv6 address (`::ffff:a.b.c.d`) is the IPv4 address it
  carries.
  """
  @spec bucket(Plug.Conn.t()) :: String.t()
  def bucket(%Plug.Conn{} = conn) do
    case address(conn) do
      {0, 0, 0, 0, 0, 0xFFFF, high, low} ->
        format({bsr(high, 8), band(high, 0xFF), bsr(low, 8), band(low, 0xFF)})

      {a, b, c, d, _, _, _, _} ->
        format({a, b, c, d, 0, 0, 0, 0}) <> "/64"

      ipv4 ->
        format(ipv4)
    end
  end

  defp address(%Plug.Conn{remote_ip: remote_ip} = conn),
    do: forwarded(conn, hops()) || remote_ip

  defp hops, do: Application.get_env(:uform, :proxy_hops, 0)

  defp forwarded(conn, hops) when is_integer(hops) and hops > 0 do
    entries =
      conn
      |> get_req_header("x-forwarded-for")
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&String.trim/1)

    with true <- length(entries) >= hops,
         {:ok, ip} <- entries |> Enum.at(-hops) |> to_charlist() |> :inet.parse_strict_address() do
      ip
    else
      _ -> nil
    end
  end

  defp forwarded(_conn, _hops), do: nil

  defp format(ip), do: ip |> :inet.ntoa() |> to_string()
end
