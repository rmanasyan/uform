defmodule UformWeb.Dev.SignInControllerTest do
  use UformWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import Uform.AccountsFixtures

  alias Uform.Accounts.User
  alias Uform.Repo
  alias UformWeb.Dev.SignInController

  # `dev_routes` is off in test, so the action is called directly.
  defp show(conn, params) do
    conn
    |> bypass_through(UformWeb.Router, :browser)
    |> get("/")
    |> SignInController.show(params)
  end

  test "signs in a seeded guest and lands on to", %{conn: conn} do
    conn = show(conn, %{"to" => "/path"})

    assert redirected_to(conn) == "/path"
    assert get_session(conn, :user_token)
  end

  test "refuses an off-site to", %{conn: conn} do
    for to <- ["https://example.com", "//example.com", "/\\example.com"] do
      assert conn |> show(%{"to" => to}) |> redirected_to() == "/today"
    end
  end

  test "a logged-in user is only redirected", %{conn: conn} do
    conn = log_in_user(conn, user_fixture())
    count = fn -> Repo.aggregate(from(u in User, where: u.guest == true), :count) end
    before = count.()

    conn = show(conn, %{"to" => "/gaps"})

    assert redirected_to(conn) == "/gaps"
    assert count.() == before
  end

  test "is not routed outside dev" do
    assert Phoenix.Router.route_info(UformWeb.Router, "GET", "/dev/sign-in", "localhost") ==
             :error
  end
end
