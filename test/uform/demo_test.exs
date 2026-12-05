defmodule Uform.DemoTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.Accounts.{Scope, User}
  alias Uform.{Demo, Paths, Profiles}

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

  test "plan/1 plans, without the database, the steps seed/2 stores" do
    {:ok, user} = Uform.Accounts.create_guest()
    scope = Scope.for_user(user)
    {:ok, _path} = Demo.seed(scope, @today)

    assert {:ok, %Uform.Planning.Outcome{plan: plan}} = Demo.plan(@today)

    planned =
      for s <- plan.steps ++ plan.skipped do
        {s.key, s.position, s.from, s.to, s.minutes, s.base_minutes, s.discount, s.transfer_from}
      end

    stored =
      for s <- Paths.active_path(scope).steps do
        {s.skill_key, s.position, s.from_level, s.to_level, s.est_minutes, s.base_minutes,
         s.discount, s.transfer_from}
      end

    assert Enum.sort(planned) == Enum.sort(stored)
  end

  test "seed/2 works for a confirmed email user too" do
    scope = user_scope_fixture()
    assert {:ok, _} = Demo.seed(scope, @today)
  end
end
