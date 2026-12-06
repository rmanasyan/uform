defmodule Mix.Tasks.Uform.Demo.ResetTest do
  use Uform.DataCase, async: false

  import ExUnit.CaptureIO
  import Uform.AccountsFixtures

  alias Mix.Tasks.Uform.Demo.Reset
  alias Uform.Accounts.Scope
  alias Uform.{Demo, Paths}

  defp run(args), do: capture_io(fn -> Reset.run(args) end)

  defp seeded_user do
    user = user_fixture()
    {:ok, _} = Demo.seed(Scope.for_user(user), Date.utc_today())
    {:ok, _} = Paths.put_step_coach(Scope.for_user(user), first_step_id(user), %{"notes" => %{}})
    user
  end

  defp first_step_id(user), do: hd(Paths.active_path(Scope.for_user(user)).steps).id

  test "resets the named learner and says what it kept" do
    user = seeded_user()

    assert run(["--email", user.email]) =~
             ~r/Reset #{Regex.escape(user.email)} as of \d{4}-\d{2}-\d{2}: version 2, \d+ steps, coach answers kept for 1 step$/m
  end

  test "--fresh keeps no coach answers" do
    user = seeded_user()
    assert run(["--email", user.email, "--fresh"]) =~ "kept for 0 steps"
  end

  test "an unknown email raises with a hint" do
    assert_raise Mix.Error, ~r/mix run priv\/repo\/seeds.exs/, fn ->
      run(["--email", "nobody@example.com"])
    end
  end
end
