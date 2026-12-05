defmodule Uform.IsolationTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.{Demo, Paths, Profiles, Repo}
  alias Uform.Paths.{PathStep, StudySession}

  @today ~D[2026-12-07]

  test "user B cannot touch user A's data" do
    a = user_scope_fixture()
    b = user_scope_fixture()
    {:ok, path} = Demo.seed(a, @today)

    pending = Paths.active_path(a).steps |> Enum.find(&(&1.status == :pending))
    done = Paths.active_path(a).steps |> Enum.find(&(&1.status == :done))
    steps_before = Repo.all(PathStep) |> Enum.sort_by(& &1.id)
    sessions_before = Repo.all(StudySession) |> Enum.sort_by(& &1.id)

    assert Profiles.get_profile(b) == nil
    assert Paths.active_path(b) == nil
    assert {:error, :not_found} = Paths.complete_step(b, pending.id)
    assert {:error, :not_found} = Paths.complete_step(b, done.id)
    assert {:error, :not_found} = Paths.log_session(b, pending.id, 20, @today)
    assert {:error, :no_profile} = Paths.progress(b, @today)
    assert {:error, :no_path} = Paths.log_missed(b, @today)
    assert {:error, :not_found} = Paths.skip_step(b, pending.id)
    assert {:error, :not_found} = Paths.reopen_step(b, done.id)
    assert Paths.list_versions(b) == []

    # Even with a profile of their own, B still sees nothing of A's.
    {:ok, _} =
      Profiles.save_profile(b, %{
        "display_name" => "B",
        "weekly_minutes" => 100,
        "study_days" => [1]
      })

    assert {:error, :not_found} = Paths.complete_step(b, pending.id)
    assert {:error, :not_found} = Paths.skip_step(b, pending.id)
    assert {:error, :not_found} = Paths.reopen_step(b, done.id)
    assert {:error, :no_goal} = Paths.progress(b, @today)

    assert Repo.all(PathStep) |> Enum.sort_by(& &1.id) == steps_before
    assert Repo.all(StudySession) |> Enum.sort_by(& &1.id) == sessions_before
    assert Paths.active_path(a).id == path.id
    assert Profiles.get_profile(a).display_name == "Alex"
  end
end
