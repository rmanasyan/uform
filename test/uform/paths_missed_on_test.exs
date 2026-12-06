defmodule Uform.PathsMissedOnTest do
  @moduledoc """
  `Paths.missed_on?/2` (M3.5 fix wave, S10): whether a date is recorded as
  missed, for the user's own path only, on any version.
  """
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths

  @today ~D[2026-12-09]

  test "says whether a date is recorded as missed, on the user's own path" do
    scope = user_scope_fixture()
    other = user_scope_fixture()
    path_fixture(scope, @today)
    yesterday = Date.add(@today, -1)

    refute Paths.missed_on?(scope, yesterday)

    {:ok, _missed} = Paths.log_missed(scope, yesterday)

    assert Paths.missed_on?(scope, yesterday)
    refute Paths.missed_on?(scope, @today)
    refute Paths.missed_on?(other, yesterday)
  end

  test "a missed day recorded on an earlier version still counts" do
    scope = user_scope_fixture()
    path_fixture(scope, @today)
    yesterday = Date.add(@today, -1)
    {:ok, _missed} = Paths.log_missed(scope, yesterday)

    profile_fixture(scope, %{"weekly_minutes" => 120})
    {:ok, %{version: 2}} = Paths.generate(scope, @today)

    assert Paths.missed_on?(scope, yesterday)
  end
end
