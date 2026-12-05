defmodule UformWeb.Plugs.ContentSecurityPolicyTest do
  use UformWeb.ConnCase, async: true

  test "browser responses carry a strict CSP with a per-request nonce", %{conn: conn} do
    conn = get(conn, ~p"/")

    [policy] = get_resp_header(conn, "content-security-policy")
    nonce = conn.assigns.csp_nonce

    assert policy =~ "default-src 'self'"
    assert policy =~ "script-src 'self' 'nonce-#{nonce}'"
    assert policy =~ "object-src 'none'"
    assert policy =~ "frame-ancestors 'self'"
  end

  test "scripts never fall back to unsafe-inline or unsafe-eval", %{conn: conn} do
    [policy] = conn |> get(~p"/") |> get_resp_header("content-security-policy")

    [script_src] =
      policy |> String.split("; ") |> Enum.filter(&String.starts_with?(&1, "script-src"))

    refute script_src =~ "unsafe-inline"
    refute script_src =~ "unsafe-eval"
  end

  test "script-src allows the request's own nonce", %{conn: conn} do
    conn = get(conn, ~p"/")
    nonce = conn.assigns.csp_nonce

    [script_src] =
      conn
      |> get_resp_header("content-security-policy")
      |> hd()
      |> String.split("; ")
      |> Enum.filter(&String.starts_with?(&1, "script-src"))

    assert script_src =~ "'nonce-#{nonce}'"
  end

  test "every inline script in the page carries the request's nonce", %{conn: conn} do
    conn = get(conn, ~p"/")
    nonce = conn.assigns.csp_nonce
    doc = conn |> html_response(200) |> LazyHTML.from_document()

    for script <- doc |> LazyHTML.query("script:not([src])") |> Enum.to_list() do
      assert LazyHTML.attribute(script, "nonce") == [nonce]
    end
  end

  test "every request gets a fresh nonce", %{conn: conn} do
    first = get(conn, ~p"/").assigns.csp_nonce
    second = get(build_conn(), ~p"/").assigns.csp_nonce

    refute first == second
  end
end
