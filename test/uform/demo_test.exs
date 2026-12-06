defmodule Uform.DemoTest do
  use Uform.DataCase, async: true

  import Ecto.Query, only: [from: 2]

  import Uform.AccountsFixtures

  alias Uform.Accounts.{Scope, User}
  alias Uform.{Demo, Paths, Profiles}
  alias Uform.Demo.Personas
  alias Uform.Skills.{Catalog, Pack}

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

  describe "reset/3" do
    defp seeded do
      scope = user_scope_fixture()
      {:ok, _} = Demo.seed(scope, Date.add(@today, -10))
      scope
    end

    defp keyed(steps), do: Map.new(steps, &{{&1.skill_key, &1.from_level, &1.to_level}, &1})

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
          %Pack.Skill{
            id: "wedging",
            name: "Wedging clay",
            level: 1,
            hours: 2,
            origin: :ai
          }
        ]
      }
    end

    test "reseeds Alex as of today, whatever the learner changed" do
      scope = seeded()
      other = user_scope_fixture()
      {:ok, _} = Demo.seed(other, @today)

      path = Paths.active_path(scope)
      [pending | _] = Enum.filter(path.steps, &(&1.status == :pending))
      {:ok, _} = Paths.complete_step(scope, pending.id)
      {:ok, _} = Profiles.exclude_goal_skills(scope, ["kubernetes"])

      {:ok, _} =
        Profiles.create_custom_skill(scope, %{
          "name" => "Sourdough",
          "category" => "backend",
          "hours" => 4,
          "requires" => []
        })

      assert {:ok, %{path: reset}} = Demo.reset(scope, @today)
      assert reset.version == 2

      fresh = Paths.active_path(other)
      assert keyed_status(Paths.active_path(scope).steps) == keyed_status(fresh.steps)
      assert Profiles.list_custom_skills(scope) == []

      active =
        Repo.all(
          from p in Uform.Paths.LearningPath,
            join: pr in assoc(p, :profile),
            where: pr.user_id == ^scope.user.id and p.status == :active
        )

      assert length(active) == 1
    end

    defp keyed_status(steps),
      do: steps |> Enum.map(&{&1.skill_key, &1.from_level, &1.to_level, &1.status}) |> Enum.sort()

    test "keeps the AI-written coach answers of the same steps" do
      scope = seeded()

      pending =
        scope |> Paths.active_path() |> Map.fetch!(:steps) |> Enum.find(&(&1.status == :pending))

      id = {pending.skill_key, pending.from_level, pending.to_level}

      {:ok, _} =
        Paths.put_step_coach(scope, pending.id, %{
          "notes" => %{"a" => 1},
          "syllabus" => %{"topics" => [%{"t" => 1}]},
          "cards" => %{"k" => %{"cards" => []}},
          "answers" => %{"k" => 1}
        })

      assert {:ok, %{path: path, kept_coach: 1}} = Demo.reset(scope, @today)
      coach = path.steps |> keyed() |> Map.fetch!(id) |> Map.fetch!(:coach)

      assert %{"notes" => %{"a" => 1}, "syllabus" => _, "cards" => _} = coach
      refute Map.has_key?(coach, "answers")
    end

    test "with keep_coach: false starts every step blank" do
      scope = seeded()
      step = scope |> Paths.active_path() |> Map.fetch!(:steps) |> hd()
      {:ok, _} = Paths.put_step_coach(scope, step.id, %{"notes" => %{"a" => 1}})

      assert {:ok, %{path: path, kept_coach: 0}} = Demo.reset(scope, @today, keep_coach: false)
      assert Enum.all?(path.steps, &(&1.coach in [nil, %{}]))
    end

    test "seeds a learner with no profile yet" do
      scope = user_scope_fixture()
      assert {:ok, %{kept_coach: 0}} = Demo.reset(scope, @today)
      assert Paths.active_path(scope)
    end

    test "drops a skill map goal and its custom skills" do
      scope = seeded()
      {:ok, _} = Profiles.adopt_pack(scope, pottery())
      assert Profiles.list_custom_skills(scope) != []

      assert {:ok, _} = Demo.reset(scope, @today)
      assert Profiles.list_custom_skills(scope) == []

      assert Profiles.get_profile(scope).active_goal.title ==
               Personas.alex().goal_template |> goal_title()
    end

    defp goal_title(template_key) do
      {:ok, template} =
        Catalog.goal_template(Catalog.dev(), template_key)

      template.title
    end

    test "leaves other learners alone" do
      scope = seeded()
      other = user_scope_fixture()
      {:ok, _} = Demo.seed(other, @today)
      before = Paths.active_path(other)
      step = hd(before.steps)
      {:ok, _} = Paths.put_step_coach(other, step.id, %{"notes" => %{"a" => 1}})
      before = Paths.active_path(other)

      assert {:ok, _} = Demo.reset(scope, @today)

      after_reset = Paths.active_path(other)
      assert after_reset.id == before.id

      assert Enum.map(after_reset.steps, &{&1.id, &1.coach}) ==
               Enum.map(before.steps, &{&1.id, &1.coach})
    end
  end
end
