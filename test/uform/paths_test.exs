defmodule Uform.PathsTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.Demo.Personas
  alias Uform.Paths
  alias Uform.Paths.{LearningPath, PathStep, Progress, StudySession}
  alias Uform.Profiles
  alias Uform.Skills.Pack

  # A Monday.
  @today ~D[2026-12-07]

  defp alex_attrs do
    alex = Personas.alex()
    a = alex.availability

    %{
      "display_name" => alex.name,
      "experience_years" => alex.experience_years,
      "weekly_minutes" => a.weekly_minutes,
      "session_minutes" => a.session_minutes,
      "study_days" => a.study_days,
      "pace" => "steady",
      "deadline" => Date.to_iso8601(a.deadline),
      "skills" =>
        for {key, level} <- alex.levels do
          %{"skill_key" => key, "level" => level, "years" => 1}
        end
    }
  end

  defp goal_scope do
    scope = user_scope_fixture()
    {:ok, _} = Profiles.save_profile(scope, alex_attrs())
    {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)
    scope
  end

  defp planned_scope do
    scope = goal_scope()
    {:ok, path} = Paths.generate(scope, @today)
    {scope, path}
  end

  defp pending(path), do: Enum.filter(path.steps, &(&1.status == :pending))

  defp step_like(path, %PathStep{} = step) do
    Enum.find(
      path.steps,
      &({&1.skill_key, &1.from_level, &1.to_level} ==
          {step.skill_key, step.from_level, step.to_level})
    )
  end

  defp put_coach(%PathStep{id: id}, coach) do
    {1, _} = Repo.update_all(from(s in PathStep, where: s.id == ^id), set: [coach: coach])
  end

  describe "generate/2" do
    test "creates version 1 with ordered steps" do
      {scope, path} = planned_scope()

      assert %LearningPath{version: 1, status: :active, diff: nil} = path
      assert path.total_minutes > 0
      assert %Date{} = path.finish_on
      assert path.goal_id == Profiles.get_profile(scope).active_goal.id

      positioned = Enum.reject(path.steps, &is_nil(&1.position))
      assert Enum.map(positioned, & &1.position) == Enum.to_list(1..length(positioned))
      assert Enum.sum_by(pending(path), & &1.est_minutes) == path.total_minutes

      # prerequisites first
      index = positioned |> Enum.with_index() |> Map.new(fn {s, i} -> {s.skill_key, i} end)

      for s <- positioned, req <- s.requires do
        assert index[req] < index[s.skill_key]
      end

      assert %LearningPath{id: id} = Paths.active_path(scope)
      assert id == path.id

      # the budget snapshot reads back as the availability it was planned with
      assert LearningPath.availability(Repo.get!(LearningPath, path.id)) ==
               %{Personas.alex().availability | pace: :steady}
    end

    test "stores skipped steps without a position" do
      {_scope, path} = planned_scope()
      skipped = Enum.filter(path.steps, &(&1.status == :skipped))
      assert Enum.all?(skipped, &is_nil(&1.position))
    end

    test "after progress keeps done steps, supersedes the old version and stores a JSON-safe diff" do
      {scope, v1} = planned_scope()
      [first | _] = pending(v1)
      {:ok, done} = Paths.complete_step(scope, first.id)

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, Date.add(@today, 1))

      assert v2.version == 2
      assert v2.status == :active
      assert Repo.get!(LearningPath, v1.id).status == :superseded

      kept = Enum.find(v2.steps, &(&1.status == :done))
      assert {kept.skill_key, kept.to_level} == {first.skill_key, first.to_level}
      assert kept.done_at == done.done_at
      assert kept.position == 1

      diff = v2.diff

      assert Enum.sort(Map.keys(diff)) ==
               ~w(added budget_changed delta_finish_days delta_minutes moved removed)

      assert diff["budget_changed"] == false
      assert %{"key" => _, "to" => _} = hd(diff["added"])

      # remaining minutes, new minus old (no time was logged here)
      old_pending = Enum.reject(pending(v1), &(&1.id == first.id))

      assert diff["delta_minutes"] ==
               Enum.sum_by(pending(v2), & &1.est_minutes) -
                 Enum.sum_by(old_pending, & &1.est_minutes)

      assert diff["delta_finish_days"] > 0
      assert {:ok, _} = Jason.encode(diff)
      # round trips through the database as plain JSON
      assert Repo.get!(LearningPath, v2.id).diff == diff

      # only one active version
      assert Repo.aggregate(from(p in LearningPath, where: p.status == :active), :count) == 1
    end

    test "the diff compares both versions from the same day, net of logged time" do
      {scope, v1} = planned_scope()
      {:ok, _} = Paths.log_session(scope, hd(pending(v1)).id, 30, @today)

      # two weeks later, a change that leaves the plan alone: only the deadline moves
      {:ok, _} = Profiles.save_profile(scope, Map.put(alex_attrs(), "deadline", "2027-12-31"))
      {:ok, v2} = Paths.generate(scope, Date.add(@today, 14))

      assert v2.version == 2
      assert %{"added" => [], "removed" => [], "moved" => []} = v2.diff
      assert v2.diff["delta_minutes"] == 0
      assert v2.diff["delta_finish_days"] == 0
      assert v2.diff["budget_changed"] == true
    end

    test "a version made only by an availability change shows no step or date change" do
      {scope, _v1} = planned_scope()

      attrs = alex_attrs() |> Map.put("pace", "sprint") |> Map.put("weekly_minutes", 600)
      {:ok, _} = Profiles.save_profile(scope, attrs)
      {:ok, v2} = Paths.generate(scope, Date.add(@today, 14))

      assert v2.version == 2
      assert %{"added" => [], "removed" => [], "moved" => []} = v2.diff
      assert v2.diff["delta_minutes"] == 0
      assert v2.diff["delta_finish_days"] == 0
      assert v2.diff["budget_changed"] == true
    end

    test "removing a skill under the same availability reports its own deltas" do
      {scope, v1} = planned_scope()
      docker = Enum.find(pending(v1), &(&1.skill_key == "docker"))
      {:ok, before} = Paths.progress(scope, @today)
      {:ok, before_steady} = before.paces.steady

      {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
      {:ok, v2} = Paths.generate(scope, @today)
      {:ok, now} = Paths.progress(scope, @today)
      {:ok, now_steady} = now.paces.steady

      assert %{"key" => "docker", "to" => docker.to_level} in v2.diff["removed"]
      assert v2.diff["delta_minutes"] == -docker.est_minutes

      assert v2.diff["delta_finish_days"] ==
               Date.diff(now_steady.finish_on, before_steady.finish_on)

      assert v2.diff["delta_finish_days"] < 0
      assert v2.diff["budget_changed"] == false
    end

    test "an unchanged plan keeps the active version instead of writing a copy" do
      {scope, v1} = planned_scope()
      {:ok, _} = Paths.log_session(scope, hd(pending(v1)).id, 30, @today)
      Paths.subscribe(scope)

      assert {:ok, %LearningPath{id: id, version: 1, steps: [_ | _]}} =
               Paths.generate(scope, @today)

      assert id == v1.id
      assert {:ok, %LearningPath{id: ^id}} = Paths.generate(scope, Date.add(@today, 14))
      assert Repo.aggregate(LearningPath, :count) == 1
      refute_received {:path_changed, _}

      # the same targets under a new goal are a new version
      {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)

      assert {:ok, %LearningPath{version: 2, diff: %{"added" => []}}} =
               Paths.generate(scope, @today)
    end

    test "finishing a step and replanning with nothing else changed keeps the version" do
      # SQL 1->2 comes first and Ecto needs it, and takes its transfer from it
      {scope, v1} = planned_scope()
      [sql | _] = pending(v1)
      assert sql.skill_key == "sql"
      assert "sql" in Enum.find(v1.steps, &(&1.skill_key == "ecto")).requires
      {:ok, _} = Paths.complete_step(scope, sql.id)

      assert {:ok, %LearningPath{id: id, version: 1}} = Paths.generate(scope, @today)
      assert id == v1.id
      assert Repo.aggregate(LearningPath, :count) == 1
    end

    test "coach notes follow their step into new versions" do
      {scope, v1} = planned_scope()
      [first, second | _] = pending(v1)
      {:ok, _} = Paths.complete_step(scope, first.id)
      put_coach(first, %{"micro_task" => "done step"})
      put_coach(second, %{"micro_task" => "pending step"})

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)

      assert v2.version == 2
      assert step_like(v2, first).coach == %{"micro_task" => "done step"}
      assert step_like(v2, second).coach == %{"micro_task" => "pending step"}
      assert Enum.count(v2.steps, & &1.coach) == 2
    end

    test "session cards follow their step into new versions" do
      {scope, v1} = planned_scope()
      [step | _] = pending(v1)

      cards = %{
        "syllabus" => %{"topics" => [%{"title" => "Joins", "sessions" => 2}], "model" => "m"},
        "cards" => %{"0.0" => %{"cards" => [%{"idea" => "i"}], "first" => 0, "topic" => "Joins"}},
        "answers" => %{"0.0" => 1}
      }

      for {top, value} <- cards,
          do: {:ok, _} = Paths.put_step_coach_in(scope, step.id, [top], value)

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)

      assert v2.version == 2
      carried = step_like(v2, step)
      refute carried.id == step.id
      assert carried.coach == cards
    end

    test "raising a goal level keeps the done step and adds the higher-level step" do
      scope = goal_scope()
      {:ok, v1} = Paths.generate(scope, @today)

      raisable = Enum.find(pending(v1), &(&1.to_level < 4 and &1.importance == :core))
      {:ok, _} = Paths.complete_step(scope, raisable.id)
      put_coach(raisable, %{"micro_task" => "lower level"})
      {:ok, _} = Profiles.add_goal_skill(scope, raisable.skill_key, raisable.to_level + 1)

      {:ok, v2} = Paths.generate(scope, @today)

      for_key = Enum.filter(v2.steps, &(&1.skill_key == raisable.skill_key))
      done = Enum.find(for_key, &(&1.status == :done))
      higher = Enum.find(for_key, &(&1.status == :pending))

      assert done.to_level == raisable.to_level
      assert higher.from_level == raisable.to_level
      assert higher.to_level == raisable.to_level + 1

      # coach notes belong to a step's exact levels
      assert done.coach == %{"micro_task" => "lower level"}
      assert higher.coach == nil

      assert %{"key" => raisable.skill_key, "to" => raisable.to_level + 1} in v2.diff["added"]
    end

    test "no profile / no goal / no path errors" do
      scope = user_scope_fixture()
      assert {:error, :no_profile} = Paths.generate(scope, @today)
      assert {:error, :no_profile} = Paths.progress(scope, @today)

      {:ok, _} = Profiles.save_profile(scope, alex_attrs())
      assert {:error, :no_goal} = Paths.generate(scope, @today)
      assert {:error, :no_goal} = Paths.progress(scope, @today)
      assert {:error, :no_path} = Paths.log_missed(scope, @today)

      {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)
      assert {:error, :no_path} = Paths.progress(scope, @today)
      assert Paths.active_path(scope) == nil
      assert {:error, :not_found} = Paths.complete_step(scope, Ecto.UUID.generate())
      assert {:error, :not_found} = Paths.complete_step(scope, "nope")
    end
  end

  describe "progress" do
    test "complete_step/2 and log_session/4 change progress" do
      {scope, path} = planned_scope()
      {:ok, p0} = Paths.progress(scope, @today)

      assert %Progress{done_count: 0, remaining_minutes: remaining} = p0
      assert remaining == path.total_minutes
      assert p0.step_count == length(pending(path))
      assert p0.next_step.id == hd(pending(path)).id
      assert p0.selected == :steady

      first = hd(pending(path))
      assert {:ok, _} = Paths.log_session(scope, first.id, 15, @today)
      {:ok, p1} = Paths.progress(scope, @today)
      assert p1.remaining_minutes == remaining - min(15, first.est_minutes)
      assert p1.next_step.id == first.id

      assert {:ok, %PathStep{status: :done, done_at: %DateTime{}}} =
               Paths.complete_step(scope, first.id)

      {:ok, p2} = Paths.progress(scope, @today)
      assert p2.done_count == 1
      assert p2.remaining_minutes == remaining - first.est_minutes
      assert p2.next_step.id == Enum.at(pending(path), 1).id
    end

    test "step_remaining maps each pending step to its remaining minutes" do
      {scope, path} = planned_scope()
      step = hd(pending(path))
      {:ok, _} = Paths.log_session(scope, step.id, 30, @today)

      {:ok, progress} = Paths.progress(scope, @today)

      assert progress.step_remaining[step.id] == max(step.est_minutes - 30, 0)

      assert Map.keys(progress.step_remaining) |> Enum.sort() ==
               path |> pending() |> Enum.map(& &1.id) |> Enum.sort()

      assert progress.remaining_minutes == progress.step_remaining |> Map.values() |> Enum.sum()
    end

    test "partial progress survives a replan" do
      {scope, v1} = planned_scope()
      target = Enum.find(pending(v1), &(&1.est_minutes > 40))
      {:ok, _} = Paths.log_session(scope, target.id, 30, @today)

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)
      {:ok, progress} = Paths.progress(scope, @today)

      # the logged 30 minutes still count against the same skill
      assert progress.remaining_minutes == v2.total_minutes - 30
    end

    test "time logged on a completed step is not charged to the step that raises it" do
      scope = goal_scope()
      {:ok, v1} = Paths.generate(scope, @today)
      raisable = Enum.find(pending(v1), &(&1.to_level < 4 and &1.importance == :core))

      {:ok, _} = Paths.log_session(scope, raisable.id, 10, @today)
      {:ok, _} = Paths.complete_step(scope, raisable.id)
      {:ok, _} = Profiles.add_goal_skill(scope, raisable.skill_key, raisable.to_level + 1)
      {:ok, v2} = Paths.generate(scope, @today)

      higher =
        Enum.find(v2.steps, &(&1.skill_key == raisable.skill_key and &1.status == :pending))

      {:ok, progress} = Paths.progress(scope, @today)
      assert progress.remaining_minutes == v2.total_minutes
      assert Enum.sum_by(pending(v2), & &1.est_minutes) == progress.remaining_minutes
      assert higher.to_level == raisable.to_level + 1
    end

    test "a missed day moves the finish date later" do
      {scope, _path} = planned_scope()
      {:ok, now} = Paths.progress(scope, @today)
      {:ok, later} = Paths.progress(scope, Date.add(@today, 3))

      assert {:ok, a} = now.paces.steady
      assert {:ok, b} = later.paces.steady
      assert Date.compare(b.finish_on, a.finish_on) == :gt

      assert {:ok, _} = Paths.log_missed(scope, @today)
      {:ok, p} = Paths.progress(scope, @today)
      assert p.missed_this_week == 1
      {:ok, p} = Paths.progress(scope, Date.add(@today, 7))
      assert p.missed_this_week == 0
    end

    test "log_session/4 caps a session at 600 minutes" do
      {scope, path} = planned_scope()
      first = hd(pending(path))

      assert {:error, %Ecto.Changeset{} = cs} = Paths.log_session(scope, first.id, 601, @today)
      assert %{minutes: [_]} = errors_on(cs)
      assert {:ok, %StudySession{minutes: 600}} = Paths.log_session(scope, first.id, 600, @today)

      # the database enforces the cap too
      assert_raise Ecto.ConstraintError, ~r/minutes_max/, fn ->
        Repo.insert!(%StudySession{
          path_id: path.id,
          skill_key: first.skill_key,
          on_date: @today,
          minutes: 601,
          status: :done
        })
      end
    end

    test "log_missed/2 records a day once per profile, across versions" do
      {scope, v1} = planned_scope()

      assert {:ok, %StudySession{} = missed} = Paths.log_missed(scope, @today)
      assert {:ok, %StudySession{id: same}} = Paths.log_missed(scope, @today)
      assert same == missed.id

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)
      assert {:ok, %StudySession{id: ^same}} = Paths.log_missed(scope, @today)
      assert {:ok, _} = Paths.log_missed(scope, Date.add(@today, 1))

      assert Repo.aggregate(from(s in StudySession, where: s.status == :missed), :count) == 2
      assert {:ok, %Progress{missed_this_week: 2}} = Paths.progress(scope, @today)

      # one missed row per path and day in the database ...
      assert_raise Ecto.ConstraintError, ~r/one_missed_per_day/, fn ->
        Repo.insert!(%StudySession{path_id: v1.id, on_date: @today, status: :missed})
      end

      # ... and a day missed on two versions still counts once
      Repo.insert!(%StudySession{path_id: v2.id, on_date: @today, status: :missed})
      assert {:ok, %Progress{missed_this_week: 2}} = Paths.progress(scope, @today)
    end

    test "log_session/4 validates minutes and ignores other users' steps" do
      {scope, path} = planned_scope()
      first = hd(pending(path))
      assert {:error, %Ecto.Changeset{}} = Paths.log_session(scope, first.id, 0, @today)

      {other, _} = planned_scope()
      assert {:error, :not_found} = Paths.log_session(other, first.id, 10, @today)
      assert {:error, :not_found} = Paths.complete_step(other, first.id)
    end
  end

  describe "versions and skipping" do
    test "list_versions/1 lists the user's versions newest first, without steps" do
      {scope, v1} = planned_scope()
      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)

      assert [%LearningPath{} = newest, %LearningPath{} = oldest] = Paths.list_versions(scope)
      assert {newest.id, newest.version, newest.status} == {v2.id, 2, :active}
      assert {oldest.id, oldest.version, oldest.status} == {v1.id, 1, :superseded}
      assert newest.diff == v2.diff
      assert oldest.diff == nil
      assert %DateTime{} = newest.inserted_at
      refute Ecto.assoc_loaded?(newest.steps)

      assert Paths.list_versions(user_scope_fixture()) == []
    end

    test "skip_step/2 moves next_step and progress past a pending step" do
      {scope, v1} = planned_scope()
      [first, second | _] = pending(v1)
      {:ok, before} = Paths.progress(scope, @today)
      Paths.subscribe(scope)

      assert {:ok, %PathStep{status: :skipped} = skipped} = Paths.skip_step(scope, first.id)
      assert skipped.position == first.position
      path_id = v1.id
      assert_receive {:path_changed, ^path_id}
      assert {:ok, %PathStep{status: :skipped}} = Paths.skip_step(scope, first.id)

      {:ok, progress} = Paths.progress(scope, @today)
      assert progress.next_step.id == second.id
      assert progress.remaining_minutes == before.remaining_minutes - first.est_minutes
      assert progress.step_count == before.step_count - 1

      # a skipped step takes no more work, and only pending steps can be skipped
      assert {:error, :not_found} = Paths.complete_step(scope, first.id)
      assert {:error, :not_found} = Paths.log_session(scope, first.id, 10, @today)
      {:ok, _} = Paths.complete_step(scope, second.id)
      assert {:error, :not_found} = Paths.skip_step(scope, second.id)
      assert {:error, :not_found} = Paths.skip_step(scope, "nope")
    end

    test "a skipped step stays skipped through a replan" do
      {scope, v1} = planned_scope()
      first = hd(pending(v1))
      {:ok, _} = Paths.skip_step(scope, first.id)

      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, v2} = Paths.generate(scope, @today)

      assert v2.version == 2
      assert %PathStep{status: :skipped, position: position} = step_like(v2, first)
      assert is_integer(position)
      refute Enum.any?(pending(v2), &(&1.skill_key == first.skill_key))
      refute %{"key" => first.skill_key, "to" => first.to_level} in v2.diff["added"]
      assert v2.total_minutes == Enum.sum_by(pending(v2), & &1.est_minutes)
    end
  end

  test "time logged before skipping a step is not charged to the step that raises it" do
    scope = goal_scope()
    {:ok, v1} = Paths.generate(scope, @today)
    raisable = Enum.find(pending(v1), &(&1.to_level < 4 and &1.importance == :core))

    {:ok, _} = Paths.log_session(scope, raisable.id, 10, @today)
    {:ok, _} = Paths.skip_step(scope, raisable.id)
    {:ok, _} = Profiles.add_goal_skill(scope, raisable.skill_key, raisable.to_level + 1)
    {:ok, v2} = Paths.generate(scope, @today)

    higher = Enum.find(pending(v2), &(&1.skill_key == raisable.skill_key))
    assert {higher.from_level, higher.to_level} == {raisable.to_level, raisable.to_level + 1}

    {:ok, progress} = Paths.progress(scope, @today)
    assert progress.remaining_minutes == v2.total_minutes
  end

  test "broadcasts path changes" do
    scope = goal_scope()
    Paths.subscribe(scope)
    {:ok, path} = Paths.generate(scope, @today)
    path_id = path.id
    assert_receive {:path_changed, ^path_id}
    {:ok, _} = Paths.log_missed(scope, @today)
    assert_receive {:path_changed, ^path_id}
  end

  test "PathStep.to_step/2 is pure and clamps remaining minutes" do
    {_scope, path} = planned_scope()
    ps = hd(pending(path))
    assert PathStep.to_step(ps, 0).minutes == ps.est_minutes
    assert PathStep.to_step(ps, ps.est_minutes + 10).minutes == 0
    done = %{ps | status: :done}
    assert PathStep.to_step(done, 5).minutes == ps.est_minutes
  end

  describe "preview/2" do
    test "without a path plans from the profile's own levels and stores nothing" do
      scope = goal_scope()

      assert {:ok, %Uform.Planning.Outcome{} = outcome} = Paths.preview(scope, @today)
      assert Enum.any?(outcome.analysis.gaps, &(&1.key == "elixir"))
      assert Repo.aggregate(LearningPath, :count) == 0

      {:ok, input} = Profiles.planning_input(scope, @today)
      assert {:ok, outcome} == Uform.Planning.build(input)
    end

    test "plans what generate/2 would: a done step's skill is no longer a gap" do
      {scope, v1} = planned_scope()
      {:ok, outcome} = Paths.preview(scope, @today)
      step = hd(pending(v1))
      assert Enum.any?(outcome.analysis.gaps, &(&1.key == step.skill_key))

      {:ok, _} = Paths.complete_step(scope, step.id)
      before = Repo.aggregate(LearningPath, :count)

      assert {:ok, outcome} = Paths.preview(scope, @today)
      refute Enum.any?(outcome.analysis.gaps, &(&1.key == step.skill_key))
      assert Enum.any?(outcome.analysis.met, &(&1.key == step.skill_key))
      assert Repo.aggregate(LearningPath, :count) == before

      # the same plan generate/2 then stores
      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, outcome} = Paths.preview(scope, @today)
      {:ok, v2} = Paths.generate(scope, @today)

      assert Enum.map(outcome.plan.steps, &{&1.key, &1.from, &1.to}) ==
               for(s <- pending(v2), do: {s.skill_key, s.from_level, s.to_level})
    end

    test "returns :no_profile and :no_goal for missing inputs" do
      scope = user_scope_fixture()
      assert {:error, :no_profile} = Paths.preview(scope, @today)

      {:ok, _} = Profiles.save_profile(scope, alex_attrs())
      assert {:error, :no_goal} = Paths.preview(scope, @today)
    end
  end

  describe "reopen_step/2" do
    test "puts a done step back to pending and progress counts it again" do
      {scope, v1} = planned_scope()
      [first, second | _] = pending(v1)
      {:ok, before} = Paths.progress(scope, @today)
      {:ok, _} = Paths.complete_step(scope, first.id)
      Paths.subscribe(scope)

      assert {:ok, %PathStep{status: :pending, done_at: nil} = reopened} =
               Paths.reopen_step(scope, first.id)

      assert reopened.position == first.position
      path_id = v1.id
      assert_receive {:path_changed, ^path_id}

      {:ok, progress} = Paths.progress(scope, @today)
      assert progress.done_count == before.done_count
      assert progress.remaining_minutes == before.remaining_minutes
      assert progress.next_step.id == first.id
      assert Map.has_key?(progress.step_remaining, first.id)

      # a pending step comes back unchanged, without a broadcast
      assert {:ok, %PathStep{status: :pending}} = Paths.reopen_step(scope, second.id)
      refute_received {:path_changed, _}
    end

    test "puts a step the learner skipped back to pending" do
      {scope, v1} = planned_scope()
      first = hd(pending(v1))
      {:ok, before} = Paths.progress(scope, @today)
      {:ok, _} = Paths.skip_step(scope, first.id)

      assert {:ok, %PathStep{status: :pending}} = Paths.reopen_step(scope, first.id)

      {:ok, progress} = Paths.progress(scope, @today)
      assert progress.step_count == before.step_count
      assert progress.next_step.id == first.id
    end

    test "refuses planner-skipped steps, other versions and other users' steps" do
      {scope, v1} = planned_scope()
      planner_skipped = Enum.find(v1.steps, &(&1.status == :skipped))
      assert planner_skipped.position == nil
      assert {:error, :not_found} = Paths.reopen_step(scope, planner_skipped.id)

      first = hd(pending(v1))
      {:ok, _} = Paths.complete_step(scope, first.id)

      {other, _} = planned_scope()
      assert {:error, :not_found} = Paths.reopen_step(other, first.id)
      assert {:error, :not_found} = Paths.reopen_step(scope, "nope")

      # a superseded version's steps are history
      {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
      {:ok, _v2} = Paths.generate(scope, @today)
      assert {:error, :not_found} = Paths.reopen_step(scope, first.id)
      assert Repo.get!(PathStep, first.id).status == :done
    end
  end

  describe "a skill map's goal" do
    defp pottery do
      %Pack{
        title: "Pottery",
        skills: [
          %Pack.Skill{
            id: "throwing",
            name: "Throwing",
            level: 2,
            hours: 12,
            requires: ["wedging"],
            origin: :ai
          },
          %Pack.Skill{id: "wedging", name: "Wedging clay", level: 1, hours: 2, origin: :ai}
        ]
      }
    end

    test "keeps none of another goal's settled steps: they leave the path and the diff says so" do
      {scope, v1} = planned_scope()
      [first, second | _] = pending(v1)
      {:ok, _} = Paths.complete_step(scope, first.id)
      {:ok, _} = Paths.skip_step(scope, second.id)

      {:ok, _goal} = Profiles.adopt_pack(scope, pottery())
      {:ok, v2} = Paths.generate(scope, @today)

      assert Enum.map(v2.steps, & &1.skill_key) == ["u-wedging-clay", "u-throwing"]
      assert Enum.all?(v2.steps, &(&1.status == :pending and &1.experience_factor == 1.0))
      assert Enum.map(v2.steps, & &1.position) == [1, 2]

      # the settled steps leave with the old pending ones
      removed = MapSet.new(v2.diff["removed"], &{&1["key"], &1["to"]})

      for step <- [first, second | pending(v1)],
          do: assert({step.skill_key, step.to_level} in removed)

      # only the done step is marked: the skipped and pending ones weren't done
      was = Map.new(v2.diff["removed"], &{{&1["key"], &1["to"]}, &1["was"]})
      assert was[{first.skill_key, first.to_level}] == "done"
      assert was[{second.skill_key, second.to_level}] == nil

      for step <- pending(v1) -- [first, second],
          do: assert(was[{step.skill_key, step.to_level}] == nil)

      # and stay in the old version's history
      old = LearningPath |> Repo.get!(v1.id) |> Repo.preload(:steps)
      assert %PathStep{status: :done} = Enum.find(old.steps, &(&1.id == first.id))
    end

    test "keeps the settled steps of its own skills" do
      scope = goal_scope()
      {:ok, _goal} = Profiles.adopt_pack(scope, pottery())
      {:ok, v1} = Paths.generate(scope, @today)
      [wedging | _] = pending(v1)
      {:ok, _} = Paths.complete_step(scope, wedging.id)

      {:ok, _goal} = Profiles.adopt_pack(scope, %{pottery() | title: "Pottery, again"})
      {:ok, v2} = Paths.generate(scope, @today)

      assert [%PathStep{skill_key: "u-wedging-clay", status: :done, position: 1}, throwing] =
               v2.steps

      assert %PathStep{skill_key: "u-throwing", status: :pending} = throwing
      refute %{"key" => "u-wedging-clay", "to" => 1} in v2.diff["removed"]
    end

    test "a template goal change still carries the done steps (C4)" do
      {scope, v1} = planned_scope()
      [first | _] = pending(v1)
      {:ok, _} = Paths.complete_step(scope, first.id)

      {:ok, _} = Profiles.set_goal_from_template(scope, "frontend-developer")
      {:ok, v2} = Paths.generate(scope, @today)

      assert %PathStep{status: :done, position: 1} = step_like(v2, first)
      refute %{"key" => first.skill_key, "to" => first.to_level} in v2.diff["removed"]
    end

    test "a software goal after it keeps none of the map's settled steps, and marks the done one" do
      scope = goal_scope()
      {:ok, _goal} = Profiles.adopt_pack(scope, pottery())
      {:ok, v1} = Paths.generate(scope, @today)
      [wedging, throwing] = pending(v1)
      {:ok, _} = Paths.complete_step(scope, wedging.id)
      {:ok, _} = Paths.skip_step(scope, throwing.id)

      {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)
      {:ok, v2} = Paths.generate(scope, @today)

      refute Enum.any?(v2.steps, &String.starts_with?(&1.skill_key, "u-"))
      refute Enum.any?(v2.steps, &(&1.status == :done))
      assert [%PathStep{position: 1} | _] = pending(v2)

      # both leave the path; only the done one is marked
      was = Map.new(v2.diff["removed"], &{{&1["key"], &1["to"]}, &1["was"]})
      assert was[{"u-wedging-clay", 1}] == "done"
      assert Map.has_key?(was, {"u-throwing", 2})
      assert was[{"u-throwing", 2}] == nil

      # and stay in the old version's history
      old = LearningPath |> Repo.get!(v1.id) |> Repo.preload(:steps)
      assert %PathStep{status: :done} = Enum.find(old.steps, &(&1.id == wedging.id))
    end

    test "a software goal keeps the done step of a skill the learner added to it" do
      scope = goal_scope()
      {:ok, _} = Profiles.add_custom_goal_skill(scope, %{"name" => "Ash Framework"}, 2)
      {:ok, v1} = Paths.generate(scope, @today)
      ash = Enum.find(v1.steps, &(&1.skill_key == "u-ash-framework"))
      {:ok, _} = Paths.complete_step(scope, ash.id)

      # a goal change carries the learner's own skill as a target
      {:ok, _} = Profiles.set_goal_from_template(scope, "frontend-developer")
      {:ok, v2} = Paths.generate(scope, @today)

      assert %PathStep{status: :done, position: 1} = step_like(v2, ash)
      refute Enum.any?(v2.diff["removed"], &(&1["key"] == "u-ash-framework"))
    end
  end

  test "progress/2 sums today's logged minutes across versions" do
    {scope, v1} = planned_scope()
    [first, second | _] = pending(v1)
    assert {:ok, %Progress{logged_today: 0}} = Paths.progress(scope, @today)

    {:ok, _} = Paths.log_session(scope, first.id, 20, @today)
    {:ok, _} = Paths.log_session(scope, first.id, 15, Date.add(@today, -1))
    {:ok, _} = Paths.log_missed(scope, @today)

    {:ok, _} = Profiles.add_goal_skill(scope, "docker", 3)
    {:ok, v2} = Paths.generate(scope, @today)
    second_v2 = step_like(v2, second)
    {:ok, _} = Paths.log_session(scope, second_v2.id, 10, @today)

    assert {:ok, %Progress{logged_today: 30}} = Paths.progress(scope, @today)
    assert {:ok, %Progress{logged_today: 15}} = Paths.progress(scope, Date.add(@today, -1))
  end
end
