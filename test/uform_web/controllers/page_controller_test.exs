defmodule UformWeb.PageControllerTest do
  use UformWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Try the demo"
  end
end
