defmodule Uform.DemoTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.Accounts.{Scope, User}
  alias Uform.{Demo, Paths, Profiles}
  alias Uform.Demo.Personas

  @today ~D[2026-12-07]

  test "start/1 creates a seeded guest" do
    assert {:ok, user} = Demo.start(@today)
    assert User.guest?(user)
    assert %{} = Paths.active_path(Scope.for_user(user))
  end

  test "seed/2 builds a path with progress" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)

    assert {:ok, path} = Demo.seed(scope, @today)
    assert path.status == :active
    assert Profiles.get_profile(scope).display_name == "Alex"

    active = Paths.active_path(scope)
    assert active.id == path.id
    assert length(active.steps) > 3

    [s1, s2, s3 | _] = active.steps
    assert s1.status == :done and s2.status == :done and s3.status == :pending
    assert DateTime.compare(s1.done_at, DateTime.utc_now()) == :lt

    {:ok, progress} = Paths.progress(scope, @today)
    assert progress.path.id == path.id

    sessions = Repo.all(Uform.Paths.StudySession)

    assert Enum.count(
             sessions,
             &(&1.status == :done and &1.minutes == 20 and &1.step_id == s3.id)
           ) == 3

    assert Enum.any?(sessions, &(&1.status == :missed and &1.on_date == Date.add(@today, -1)))
  end

  test "seed/2 replans once: Alex drops Docker, as the landing page shows" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, _path} = Demo.seed(scope, @today)
    {:ok, landing} = Demo.landing(@today)

    assert [%{version: 2, status: :active} = v2, %{version: 1, status: :superseded, diff: nil}] =
             Paths.list_versions(scope)

    assert landing.change.dropped == ["docker"]
    assert v2.diff == Map.put(landing.change.diff, "budget_changed", false)
    refute Enum.any?(Paths.active_path(scope).steps, &(&1.skill_key == "docker"))
  end

  test "seed/2 dates both versions before the first step was done" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, path} = Demo.seed(scope, @today)

    [v2, v1] = Enum.map(Paths.list_versions(scope), &DateTime.to_date(&1.inserted_at))
    first_done = path.steps |> hd() |> Map.fetch!(:done_at) |> DateTime.to_date()

    assert Date.before?(v1, v2)
    assert Date.before?(v2, first_done)
  end

  test "plan/1 plans, without the database, the version 1 seed/2 stores" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, _path} = Demo.seed(scope, @today)

    assert {:ok, %Uform.Planning.Outcome{plan: plan}} = Demo.plan(@today)
    assert planned(plan) == scope |> version(1) |> stored()
  end

  test "plan/2 without Docker plans the version 2 seed/2 stores" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, _path} = Demo.seed(scope, @today)

    assert {:ok, %Uform.Planning.Outcome{plan: plan}} = Demo.plan(@today, ["docker"])
    assert planned(plan) == scope |> version(2) |> stored()
  end

  defp version(scope, n) do
    scope
    |> Paths.list_versions()
    |> Enum.find(&(&1.version == n))
    |> Repo.preload(:steps)
  end

  defp planned(plan) do
    Enum.sort(
      for s <- plan.steps ++ plan.skipped do
        {s.key, s.position, s.from, s.to, s.minutes, s.base_minutes, s.discount, s.transfer_from}
      end
    )
  end

  defp stored(path) do
    Enum.sort(
      for s <- path.steps do
        {s.skill_key, s.position, s.from_level, s.to_level, s.est_minutes, s.base_minutes,
         s.discount, s.transfer_from}
      end
    )
  end

  test "seed/2 gives Alex's skills believable years, none longer than the career" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, _path} = Demo.seed(scope, @today)
    alex = Personas.alex()

    years = Map.new(Profiles.get_profile(scope).skills, &{&1.skill_key, &1.years})

    assert years == Map.new(alex.years, fn {key, y} -> {key, y * 1.0} end)
    assert Map.keys(alex.years) |> Enum.sort() == Map.keys(alex.levels) |> Enum.sort()
    assert years |> Map.values() |> Enum.uniq() |> length() > 2
    assert Enum.all?(Map.values(years), &(&1 > 0 and &1 <= alex.experience_years))
  end

  test "seed/2 works for a confirmed email user too" do
    scope = user_scope_fixture()
    assert {:ok, _} = Demo.seed(scope, @today)
  end
end
