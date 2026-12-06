defmodule UformWeb.DemoLimitTest do
  # Narrows the global demo limit, so it must not run beside other tests.
  use UformWeb.ConnCase, async: false

  alias Uform.{Accounts, Repo}
  alias Uform.Accounts.User

  setup do
    limits = Application.fetch_env!(:uform, :rate_limits)
    Application.put_env(:uform, :rate_limits, Keyword.put(limits, :demo, {1, :timer.hours(1)}))
    on_exit(fn -> Application.put_env(:uform, :rate_limits, limits) end)
  end

  defp from(conn, ip), do: %{conn | remote_ip: ip}

  test "a second demo from the same address is refused and creates no guest", %{conn: conn} do
    first = conn |> from({198, 51, 100, 20}) |> post(~p"/demo")
    assert redirected_to(first) == ~p"/today"
    guests = Repo.aggregate(User, :count)

    second = build_conn() |> from({198, 51, 100, 20}) |> post(~p"/demo")

    assert redirected_to(second) == ~p"/"

    assert Phoenix.Flash.get(second.assigns.flash, :error) ==
             "You've started a lot of demos from here. Try again in an hour."

    assert Repo.aggregate(User, :count) == guests
    refute get_session(second, :user_token)
  end

  test "a different address still gets in", %{conn: conn} do
    first = conn |> from({198, 51, 100, 21}) |> post(~p"/demo")
    assert redirected_to(first) == ~p"/today"

    other = build_conn() |> from({198, 51, 100, 22}) |> post(~p"/demo")
    assert redirected_to(other) == ~p"/today"
    assert {_user, _} = Accounts.get_user_by_session_token(get_session(other, :user_token))
  end

  test "another IPv6 address in the same /64 shares the limit", %{conn: conn} do
    first = conn |> from({0x2001, 0xDB8, 0x7, 0x64, 0, 0, 0, 1}) |> post(~p"/demo")
    assert redirected_to(first) == ~p"/today"
    guests = Repo.aggregate(User, :count)

    rotated =
      build_conn() |> from({0x2001, 0xDB8, 0x7, 0x64, 0xA, 0xB, 0xC, 0xD}) |> post(~p"/demo")

    assert redirected_to(rotated) == ~p"/"
    assert Repo.aggregate(User, :count) == guests

    # the next /64 is someone else
    other = build_conn() |> from({0x2001, 0xDB8, 0x7, 0x65, 0, 0, 0, 1}) |> post(~p"/demo")
    assert redirected_to(other) == ~p"/today"
  end
end
