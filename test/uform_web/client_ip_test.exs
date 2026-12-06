defmodule UformWeb.ClientIpTest do
  use ExUnit.Case, async: false

  import Plug.Test, only: [conn: 2]

  alias UformWeb.ClientIp

  setup do
    previous = Application.get_env(:uform, :proxy_hops)
    on_exit(fn -> Application.put_env(:uform, :proxy_hops, previous) end)
  end

  defp request(forwarded, remote_ip \\ {10, 0, 0, 1}) do
    conn = %{conn(:get, "/") | remote_ip: remote_ip}
    if forwarded, do: Plug.Conn.put_req_header(conn, "x-forwarded-for", forwarded), else: conn
  end

  defp hops(n), do: Application.put_env(:uform, :proxy_hops, n)

  test "with no proxy hops it uses the socket's address and ignores the header" do
    hops(0)
    assert ClientIp.get(request("6.6.6.6")) == "10.0.0.1"
  end

  test "the right-most entry wins, so a spoofed prefix can't dodge the limit" do
    hops(1)
    assert ClientIp.get(request("6.6.6.6, 203.0.113.7")) == "203.0.113.7"
  end

  test "two hops take the second entry from the right" do
    hops(2)
    assert ClientIp.get(request("6.6.6.6, 203.0.113.7, 198.51.100.9")) == "203.0.113.7"
  end

  test "a header shorter than the hop count falls back to the socket's address" do
    hops(2)
    assert ClientIp.get(request("203.0.113.7")) == "10.0.0.1"
  end

  test "a missing or garbage header falls back to the socket's address" do
    hops(1)
    assert ClientIp.get(request(nil)) == "10.0.0.1"
    assert ClientIp.get(request("not an address")) == "10.0.0.1"
    assert ClientIp.get(request("")) == "10.0.0.1"
  end

  test "IPv6 works on both sides" do
    hops(1)
    assert ClientIp.get(request("6.6.6.6, 2001:db8::1")) == "2001:db8::1"
    assert ClientIp.get(request(nil, {0, 0, 0, 0, 0, 0, 0, 1})) == "::1"
  end

  describe "bucket/1" do
    test "an IPv4 address is its own bucket" do
      hops(1)
      assert ClientIp.bucket(request("6.6.6.6, 203.0.113.7")) == "203.0.113.7"
      assert ClientIp.bucket(request("203.0.113.8")) == "203.0.113.8"
      assert ClientIp.bucket(request(nil, {198, 51, 100, 20})) == "198.51.100.20"
    end

    test "two IPv6 addresses in one /64 share a bucket, so rotating within it can't dodge the limit" do
      hops(1)
      one = ClientIp.bucket(request("2001:db8:1:2:aaaa:bbbb:cccc:1"))
      two = ClientIp.bucket(request("2001:db8:1:2::9"))

      assert one == two
      assert one == "2001:db8:1:2::/64"
      refute ClientIp.bucket(request("2001:db8:1:3::1")) == one
    end

    test "the socket's IPv6 address is masked the same way" do
      hops(0)

      assert ClientIp.bucket(request(nil, {0x2001, 0xDB8, 0, 5, 1, 2, 3, 4})) ==
               "2001:db8:0:5::/64"
    end

    test "an IPv4-mapped IPv6 address keys as the IPv4 address it carries" do
      hops(1)
      assert ClientIp.bucket(request("::ffff:203.0.113.7")) == "203.0.113.7"
      refute ClientIp.bucket(request("::ffff:203.0.113.8")) == "203.0.113.7"
    end
  end
end
