defmodule Uform.ProfilesTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.Demo.Personas
  alias Uform.Planning
  alias Uform.Planning.{Outcome, Schedule, Target}
  alias Uform.Profiles
  alias Uform.Profiles.{CustomSkill, Goal, GoalSkill, Profile}
  alias Uform.Skills.{Catalog, Graph, Pack}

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

  defp profile_scope(attrs \\ alex_attrs()) do
    scope = user_scope_fixture()
    {:ok, _} = Profiles.save_profile(scope, attrs)
    scope
  end

  defp goal_scope do
    scope = profile_scope()
    {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)
    scope
  end

  defp goal_skills(scope), do: Profiles.get_profile(scope).active_goal.goal_skills
  defp goal_skill(scope, key), do: Enum.find(goal_skills(scope), &(&1.skill_key == key))

  describe "save_profile/2" do
    test "inserts then updates with nested skills" do
      scope = user_scope_fixture()
      assert Profiles.get_profile(scope) == nil

      assert {:ok, %Profile{} = profile} = Profiles.save_profile(scope, alex_attrs())
      assert profile.user_id == scope.user.id
      assert profile.pace == :steady
      assert profile.deadline == ~D[2027-06-30]

      loaded = Profiles.get_profile(scope)
      assert length(loaded.skills) == map_size(Personas.alex().levels)
      assert loaded.active_goal == nil

      attrs =
        alex_attrs()
        |> Map.put("pace", "gentle")
        |> Map.put("skills", [
          %{"skill_key" => "javascript", "level" => 3, "years" => 2},
          %{"skill_key" => "elixir", "level" => 1, "years" => 0}
        ])

      assert {:ok, updated} = Profiles.save_profile(scope, attrs)
      assert updated.id == profile.id
      assert updated.pace == :gentle

      loaded = Profiles.get_profile(scope)
      levels = Map.new(loaded.skills, &{&1.skill_key, &1.level})
      assert levels == %{"javascript" => 3, "elixir" => 1}
    end

    test "rejects invalid availability" do
      scope = user_scope_fixture()

      for {field, value} <- [
            {"experience_years", -1},
            {"weekly_minutes", 0},
            {"session_minutes", 4},
            {"session_minutes", 121},
            {"study_days", []},
            {"study_days", [0, 1]},
            {"study_days", [8]},
            {"pace", "warp"}
          ] do
        attrs = Map.put(alex_attrs(), field, value)
        assert {:error, %Ecto.Changeset{} = cs} = Profiles.save_profile(scope, attrs)
        assert Map.has_key?(errors_on(cs), String.to_existing_atom(field)), field
      end

      assert Profiles.get_profile(scope) == nil
    end

    test "rejects unknown skills and out-of-range levels" do
      scope = user_scope_fixture()

      for skill <- [
            %{"skill_key" => "no-such-skill", "level" => 1},
            %{"skill_key" => "git", "level" => 5}
          ] do
        attrs = Map.put(alex_attrs(), "skills", [skill])
        assert {:error, %Ecto.Changeset{}} = Profiles.save_profile(scope, attrs)
      end
    end

    test "ignores timezone: today comes from the caller, and there is no tz database" do
      scope = user_scope_fixture()
      attrs = Map.put(alex_attrs(), "timezone", "Not/A_Zone")

      assert {:ok, %Profile{timezone: "Etc/UTC"}} = Profiles.save_profile(scope, attrs)
      assert Profiles.get_profile(scope).timezone == "Etc/UTC"
    end

    test "change_profile/3 returns a changeset" do
      scope = user_scope_fixture()

      assert %Ecto.Changeset{valid?: true} =
               Profiles.change_profile(scope, %Profile{}, alex_attrs())

      assert %Ecto.Changeset{valid?: false} = Profiles.change_profile(scope, %Profile{}, %{})
    end

    test "is scoped to the user and broadcasts changes" do
      scope = user_scope_fixture()
      other = profile_scope()
      Profiles.subscribe(scope)

      assert {:ok, _} = Profiles.save_profile(scope, alex_attrs())
      id = scope.user.id
      assert_receive {:profile_changed, ^id}

      assert Profiles.get_profile(scope).id != Profiles.get_profile(other).id
    end
  end

  describe "goals" do
    test "set_goal_from_template/2 stores template targets and deactivates the old goal" do
      scope = profile_scope()
      assert {:error, :unknown_template} = Profiles.set_goal_from_template(scope, "nope")

      key = Personas.alex().goal_template
      assert {:ok, %Goal{} = first} = Profiles.set_goal_from_template(scope, key)
      assert first.active
      assert first.source == :template
      assert first.goal_skills != []
      assert Enum.all?(first.goal_skills, &(&1.origin == :template and not &1.excluded))

      assert Profiles.get_profile(scope).active_goal.id == first.id

      other = Enum.find(Catalog.dev().goal_templates, &(&1.key != key)).key
      assert {:ok, second} = Profiles.set_goal_from_template(scope, other)
      assert Profiles.get_profile(scope).active_goal.id == second.id
      refute Repo.get!(Goal, first.id).active
    end

    test "set_goal/3 stores arbitrary targets" do
      scope = profile_scope()

      attrs = %{kind: :role, title: "Custom", description: "d", source: :keywords}
      targets = [%Target{key: "elixir", level: 3, importance: :recommended, origin: :keywords}]

      assert {:ok, goal} = Profiles.set_goal(scope, attrs, targets)
      assert [%GoalSkill{skill_key: "elixir", target_level: 3} = gs] = goal.goal_skills
      assert gs.importance == :recommended
      assert gs.origin == :keywords

      bad = [%Target{key: "no-such-skill", level: 3}]
      assert {:error, %Ecto.Changeset{}} = Profiles.set_goal(scope, attrs, bad)
      assert Profiles.get_profile(scope).active_goal.id == goal.id
    end

    test "set_goal/3 refuses an empty goal and never drops non-Target entries" do
      scope = profile_scope()
      attrs = %{kind: :role, title: "Custom", description: "d", source: :keywords}

      assert {:error, :no_targets} = Profiles.set_goal(scope, attrs, [])

      mixed = [%Target{key: "elixir", level: 3}, %{key: "phoenix", level: 2}]
      assert_raise FunctionClauseError, fn -> Profiles.set_goal(scope, attrs, mixed) end

      assert Profiles.get_profile(scope).active_goal == nil
      assert {:error, :no_profile} = Profiles.set_goal(user_scope_fixture(), attrs, [])
    end

    test "no profile / no goal errors" do
      scope = user_scope_fixture()
      today = ~D[2026-12-05]

      assert {:error, :no_profile} = Profiles.set_goal_from_template(scope, "x")
      assert {:error, :no_profile} = Profiles.planning_input(scope, today)

      {:ok, _} = Profiles.save_profile(scope, alex_attrs())
      assert {:error, :no_goal} = Profiles.planning_input(scope, today)
      assert {:error, :no_goal} = Profiles.add_goal_skill(scope, "git", 2)
      assert {:error, :no_goal} = Profiles.exclude_goal_skill(scope, "git")
      assert {:error, :no_goal} = Profiles.exclude_goal_skills(scope, ["git"])
      assert {:error, :no_goal} = Profiles.include_goal_skill(scope, "git")
    end

    test "add/exclude/include goal skills" do
      scope = goal_scope()

      # a goal skill: excluded in place, then restored
      target = hd(goal_skills(scope))

      assert {:ok, %GoalSkill{excluded: true}} =
               Profiles.exclude_goal_skill(scope, target.skill_key)

      assert goal_skill(scope, target.skill_key).excluded
      assert :ok = Profiles.include_goal_skill(scope, target.skill_key)
      refute goal_skill(scope, target.skill_key).excluded

      # a derived prerequisite: excluded through an extra row, include removes it again
      template_keys = MapSet.new(goal_skills(scope), & &1.skill_key)
      prereq = "functional-programming"
      refute MapSet.member?(template_keys, prereq)

      assert {:ok, %GoalSkill{} = row} = Profiles.exclude_goal_skill(scope, prereq)
      assert row.excluded and row.origin == :user and row.target_level == 1
      assert goal_skill(scope, prereq).excluded

      assert :ok = Profiles.include_goal_skill(scope, prereq)
      assert goal_skill(scope, prereq) == nil

      # adding a skill, then excluding and including it keeps it as a target
      assert {:error, :unknown_skill} = Profiles.add_goal_skill(scope, "no-such-skill", 2)
      assert {:error, %Ecto.Changeset{}} = Profiles.add_goal_skill(scope, "rust", 5)

      assert {:ok, %GoalSkill{origin: :user, target_level: 2}} =
               Profiles.add_goal_skill(scope, "rust", 2)

      assert {:ok, %GoalSkill{excluded: true}} = Profiles.exclude_goal_skill(scope, "rust")
      assert :ok = Profiles.include_goal_skill(scope, "rust")
      assert %GoalSkill{excluded: false, target_level: 2} = goal_skill(scope, "rust")

      # re-adding an excluded derived prerequisite makes it a real target
      {:ok, _} = Profiles.exclude_goal_skill(scope, prereq)

      assert {:ok, %GoalSkill{excluded: false, target_level: 3}} =
               Profiles.add_goal_skill(scope, prereq, 3)
    end
  end

  describe "exclude_goal_skills/2" do
    test "excludes every key in one change and broadcasts once" do
      scope = goal_scope()
      target = hd(goal_skills(scope)).skill_key
      prereq = "functional-programming"
      user_id = scope.user.id
      :ok = Profiles.subscribe(scope)

      assert {:ok, [%GoalSkill{excluded: true} = first, %GoalSkill{excluded: true} = carrier]} =
               Profiles.exclude_goal_skills(scope, [target, prereq, target])

      assert first.skill_key == target
      assert carrier.skill_key == prereq and carrier.origin == :user
      assert goal_skill(scope, target).excluded
      assert goal_skill(scope, prereq).excluded
      assert_received {:profile_changed, ^user_id}
      refute_received {:profile_changed, _}
    end

    test "no keys changes nothing and broadcasts nothing" do
      scope = goal_scope()
      :ok = Profiles.subscribe(scope)

      assert {:ok, []} = Profiles.exclude_goal_skills(scope, [])
      refute_received {:profile_changed, _}
    end

    test "an unknown key leaves every row unchanged" do
      scope = goal_scope()
      target = hd(goal_skills(scope)).skill_key
      before = goal_skills(scope)
      :ok = Profiles.subscribe(scope)

      assert {:error, :unknown_skill} =
               Profiles.exclude_goal_skills(scope, [target, "functional-programming", "nope"])

      assert goal_skills(scope) == before
      refute_received {:profile_changed, _}
    end
  end

  describe "custom skills" do
    test "custom skill keys are u- prefixed, unique per user, and appear in graph/1" do
      scope = user_scope_fixture()
      refute Map.has_key?(Profiles.graph(scope).skills, "u-event-sourcing")

      attrs = %{
        name: "Event Sourcing",
        category_key: "elixir",
        complexity: 1.2,
        prerequisites: [%{key: "elixir", min_level: 2}, %{key: "sql", min_level: 1}]
      }

      assert {:ok, %CustomSkill{key: "u-event-sourcing", origin: :user}} =
               Profiles.create_custom_skill(scope, attrs)

      assert {:error, cs} = Profiles.create_custom_skill(scope, attrs)
      assert %{name: [_]} = errors_on(cs)

      # another user may use the same name
      assert {:ok, _} = Profiles.create_custom_skill(user_scope_fixture(), attrs)

      graph = Profiles.graph(scope)
      assert {:ok, skill} = Graph.skill(graph, "u-event-sourcing")
      assert skill.origin == :user
      assert skill.complexity == 1.2
      assert Enum.sort(Graph.requires(graph, "u-event-sourcing")) == [{"elixir", 2}, {"sql", 1}]
      assert [%CustomSkill{key: "u-event-sourcing"}] = Profiles.list_custom_skills(scope)
      assert Profiles.list_custom_skills(user_scope_fixture()) == []
      assert Graph.acyclic?(graph)

      # custom skills are valid profile and goal skills
      {:ok, _} = Profiles.save_profile(scope, alex_attrs())
      {:ok, _} = Profiles.set_goal_from_template(scope, Personas.alex().goal_template)
      assert {:ok, %GoalSkill{}} = Profiles.add_goal_skill(scope, "u-event-sourcing", 2)
    end

    test "add_custom_goal_skill/3 creates the skill and adds it to the goal" do
      scope = goal_scope()
      :ok = Profiles.subscribe(scope)
      user_id = scope.user.id
      attrs = %{"name" => "Ash Framework", "prerequisites" => [%{"key" => "elixir"}]}

      assert {:ok, %{custom_skill: skill, goal_skill: goal_skill}} =
               Profiles.add_custom_goal_skill(scope, attrs, 3)

      assert %CustomSkill{key: "u-ash-framework", prerequisites: [%{key: "elixir"}]} = skill

      assert %GoalSkill{skill_key: "u-ash-framework", target_level: 3} = goal_skill
      assert goal_skill.origin == :user and goal_skill.importance == :core
      assert goal_skill(scope, "u-ash-framework").id == goal_skill.id
      assert_received {:profile_changed, ^user_id}
      refute_received {:profile_changed, _}
    end

    test "add_custom_goal_skill/3 saves nothing when either row fails" do
      attrs = %{"name" => "Ash Framework"}

      no_goal = profile_scope()
      assert {:error, :no_goal} = Profiles.add_custom_goal_skill(no_goal, attrs, 2)
      assert Profiles.list_custom_skills(no_goal) == []

      scope = goal_scope()

      assert {:error, %Ecto.Changeset{} = bad_level} =
               Profiles.add_custom_goal_skill(scope, attrs, 9)

      assert %{target_level: [_]} = errors_on(bad_level)
      assert Profiles.list_custom_skills(scope) == []
      assert goal_skill(scope, "u-ash-framework") == nil

      assert {:error, %Ecto.Changeset{} = bad_name} =
               Profiles.add_custom_goal_skill(scope, %{"name" => ""}, 2)

      assert %{name: [_]} = errors_on(bad_name)
      assert Profiles.list_custom_skills(scope) == []
    end

    test "change_custom_skill/2 validates against the user's graph without saving" do
      scope = user_scope_fixture()

      assert %Ecto.Changeset{valid?: true} =
               changeset =
               Profiles.change_custom_skill(scope, %{name: "Event Sourcing", complexity: 1.0})

      assert Ecto.Changeset.get_field(changeset, :key) == "u-event-sourcing"
      assert Ecto.Changeset.get_field(changeset, :user_id) == scope.user.id

      bad = %{name: "Thing", complexity: 1.0, prerequisites: [%{key: "nope", min_level: 2}]}
      assert %Ecto.Changeset{valid?: false} = Profiles.change_custom_skill(scope, bad)
      assert %Ecto.Changeset{valid?: false} = Profiles.change_custom_skill(scope)
      assert Profiles.list_custom_skills(scope) == []
    end

    test "rejects unknown prerequisites and bad input" do
      scope = user_scope_fixture()
      base = %{name: "Thing", category_key: "elixir", complexity: 1.0, prerequisites: []}

      bad = [
        %{base | prerequisites: [%{key: "no-such-skill", min_level: 2}]},
        %{base | prerequisites: [%{key: "elixir", min_level: 9}]},
        %{base | name: ""},
        %{base | name: "!!!"},
        %{base | complexity: 0},
        %{base | category_key: "no-such-skill"}
      ]

      for attrs <- bad do
        assert {:error, %Ecto.Changeset{}} = Profiles.create_custom_skill(scope, attrs),
               inspect(attrs)
      end
    end
  end

  describe "planning_input/2" do
    test "feeds Uform.Planning.build/1" do
      scope = goal_scope()
      alex = Personas.alex()
      today = ~D[2026-12-07]

      assert {:ok, input} = Profiles.planning_input(scope, today)
      assert input.from == today
      assert input.levels == alex.levels |> Map.new()
      assert input.experience_years == alex.experience_years
      assert input.availability == alex.availability
      assert input.excluded == MapSet.new()
      assert Enum.all?(input.targets, &match?(%Target{}, &1))
      assert %Graph{} = input.graph

      assert {:ok, %Outcome{plan: %{steps: [_ | _]}}} = Planning.build(input)
    end

    test "excluded and added goal skills flow into the input" do
      scope = goal_scope()
      {:ok, _} = Profiles.exclude_goal_skill(scope, "functional-programming")
      {:ok, _} = Profiles.add_goal_skill(scope, "rust", 2)
      target = hd(goal_skills(scope))
      {:ok, _} = Profiles.exclude_goal_skill(scope, target.skill_key)

      assert {:ok, input} = Profiles.planning_input(scope, ~D[2026-12-07])
      assert input.excluded == MapSet.new(["functional-programming", target.skill_key])
      keys = Enum.map(input.targets, & &1.key)
      assert "rust" in keys
      refute target.skill_key in keys
      refute "functional-programming" in keys
      assert {:ok, %Outcome{}} = Planning.build(input)
    end
  end

  describe "preview_pack/3" do
    defp pottery_pack do
      %Pack{
        topic: "pottery",
        title: "Pottery",
        skills: [
          %Pack.Skill{id: "glazing", name: "Glazing", level: 2, hours: 8, requires: ["throwing"]},
          %Pack.Skill{
            id: "throwing",
            name: "Throwing",
            level: 2,
            hours: 12,
            requires: ["wedging"]
          },
          %Pack.Skill{id: "wedging", name: "Wedging clay", level: 1, hours: 2}
        ]
      }
    end

    test "plans the pack's skills in prerequisite order on the profile's week" do
      scope = profile_scope()
      today = ~D[2026-12-07]

      assert {:ok, %Outcome{plan: plan, paces: paces}} =
               Profiles.preview_pack(scope, pottery_pack(), today)

      assert Enum.map(plan.steps, & &1.key) == ["u-wedging-clay", "u-throwing", "u-glazing"]
      # nothing the learner knows counts in a new field: every step starts at zero
      assert Enum.map(plan.steps, &{&1.from, &1.to}) == [{0, 1}, {0, 2}, {0, 2}]
      assert {:ok, %Schedule{finish_on: %Date{} = finish_on}} = paces.steady
      assert Date.after?(finish_on, today)
      # years as a developer don't count in another field: no experience factor
      assert Enum.all?(plan.steps, &(&1.experience_factor == 1.0))
      # so a row's planned time is about the hours it asked for
      assert Enum.map(plan.steps, & &1.minutes) == [120, 720, 480]
    end

    test "is :no_profile for a user without a profile" do
      scope = user_scope_fixture()

      assert {:error, :no_profile} = Profiles.preview_pack(scope, pottery_pack(), ~D[2026-12-07])
    end
  end
end
