defmodule UformWeb.DemoControllerTest do
  use UformWeb.ConnCase, async: true

  import Uform.AccountsFixtures

  alias Uform.{Accounts, Paths, Repo}
  alias Uform.Accounts.{Scope, User}

  test "POST /demo logs in a seeded guest", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    assert redirected_to(conn) == ~p"/today"

    token = get_session(conn, :user_token)
    assert token
    {user, _} = Accounts.get_user_by_session_token(token)
    assert User.guest?(user)
    assert %{steps: [_ | _]} = Paths.active_path(Scope.for_user(user))
  end

  test "POST /demo seeds from the browser's local date", %{conn: conn} do
    today = Date.to_iso8601(Date.utc_today())
    conn = post(conn, ~p"/demo", %{"today" => today})
    assert redirected_to(conn) == ~p"/today"

    {user, _} = Accounts.get_user_by_session_token(get_session(conn, :user_token))
    assert %{steps: [_ | _]} = Paths.active_path(Scope.for_user(user))
  end

  test "POST /demo remembers the guest, so closing the browser keeps the demo", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    assert %{max_age: max_age} = conn.resp_cookies["_uform_web_user_remember_me"]
    assert max_age > 0
  end

  test "POST /demo with a logged-in real user creates nothing", %{conn: conn} do
    user = user_fixture()
    before = Repo.aggregate(User, :count)
    conn = conn |> log_in_user(user) |> post(~p"/demo")
    assert redirected_to(conn) == ~p"/"
    assert Repo.aggregate(User, :count) == before
  end

  test "POST /demo with a logged-in guest keeps that guest", %{conn: conn} do
    {:ok, guest} = Accounts.create_guest()
    conn = log_in_user(conn, guest)
    token = get_session(conn, :user_token)
    before = Repo.aggregate(User, :count)

    conn = post(conn, ~p"/demo")

    assert redirected_to(conn) == ~p"/"
    assert Repo.aggregate(User, :count) == before
    assert get_session(conn, :user_token) == token
  end

  test "home page has a Try the demo button", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    assert html =~ "Try the demo"
    assert html =~ ~s(action="/demo")
  end

  test "nav shows Guest (demo) for guests", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    html = conn |> recycle() |> get(~p"/") |> html_response(200)
    assert html =~ "Guest (demo)"
  end
end
