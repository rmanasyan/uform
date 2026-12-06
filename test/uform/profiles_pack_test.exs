defmodule Uform.ProfilesPackTest do
  @moduledoc """
  `Uform.Profiles.adopt_pack/2` (D14): a reviewed skill map becomes the
  learner's custom skills and their active goal, planned like any other.
  """
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.{Paths, Profiles, Repo}
  alias Uform.Profiles.Goal
  alias Uform.Skills.Pack

  @today ~D[2026-12-07]

  setup do
    scope = user_scope_fixture()
    profile_fixture(scope)
    %{scope: scope}
  end

  defp pottery_pack do
    %Pack{
      topic: "pottery",
      title: "Pottery",
      kind: :project,
      skills: [
        %Pack.Skill{
          id: "glazing",
          name: "Glazing",
          level: 2,
          hours: 8,
          requires: ["throwing"],
          origin: :ai
        },
        %Pack.Skill{
          id: "throwing",
          name: "Throwing",
          level: 2,
          hours: 12,
          requires: ["wedging"],
          origin: :ai
        },
        %Pack.Skill{id: "wedging", name: "Wedging clay", level: 1, hours: 2, origin: :user}
      ]
    }
  end

  defp custom_skills(scope), do: Map.new(Profiles.list_custom_skills(scope), &{&1.key, &1})

  defp goal_rows(scope) do
    for gs <- Profiles.get_profile(scope).active_goal.goal_skills,
        do: {gs.skill_key, gs.target_level, gs.origin, gs.importance}
  end

  test "saves each row as a custom skill with its origin, complexity and edges", %{scope: scope} do
    assert {:ok, %Goal{}} = Profiles.adopt_pack(scope, pottery_pack())

    skills = custom_skills(scope)
    assert Map.keys(skills) == ["u-glazing", "u-throwing", "u-wedging-clay"]

    # hours over the level's band hours (10 h for working, 2 h for aware)
    assert %{name: "Glazing", origin: :ai, complexity: 0.8, category_key: nil} =
             skills["u-glazing"]

    assert [%{key: "u-throwing", min_level: 2}] = skills["u-glazing"].prerequisites
    assert %{origin: :ai, complexity: 1.2} = skills["u-throwing"]
    # the edge asks for the required row's own level
    assert [%{key: "u-wedging-clay", min_level: 1}] = skills["u-throwing"].prerequisites
    assert %{origin: :user, complexity: 1.0, prerequisites: []} = skills["u-wedging-clay"]
  end

  test "makes an active goal of source :pack that targets every row at its level", %{
    scope: scope
  } do
    goal_fixture(scope)
    :ok = Profiles.subscribe(scope)

    assert {:ok, %Goal{id: id}} = Profiles.adopt_pack(scope, pottery_pack())

    assert %Goal{id: ^id, source: :pack, kind: :project, title: "Pottery", active: true} =
             Profiles.get_profile(scope).active_goal

    assert goal_rows(scope) == [
             {"u-glazing", 2, :ai, :core},
             {"u-throwing", 2, :ai, :core},
             {"u-wedging-clay", 1, :ai, :core}
           ]

    # the old goal stays, inactive
    assert Repo.aggregate(Goal, :count) == 2
    assert_received {:profile_changed, _user_id}
    refute_received {:profile_changed, _user_id}
  end

  test "doesn't carry over the old goal's user-added skill", %{scope: scope} do
    goal_fixture(scope)
    {:ok, _} = Profiles.add_goal_skill(scope, "graphql", 2)

    {:ok, _} = Profiles.adopt_pack(scope, pottery_pack())

    keys = Enum.map(goal_rows(scope), &elem(&1, 0))
    assert keys == ["u-glazing", "u-throwing", "u-wedging-clay"]
    refute "graphql" in keys
  end

  test "a second adopt with the same names updates the skills instead of failing", %{
    scope: scope
  } do
    {:ok, first} = Profiles.adopt_pack(scope, pottery_pack())
    %{"u-glazing" => glazing} = custom_skills(scope)

    [glazing_row, throwing_row, wedging_row] = pottery_pack().skills

    again = %{
      pottery_pack()
      | title: "Pottery, again",
        skills: [
          %{glazing_row | hours: 12, requires: []},
          throwing_row,
          %{wedging_row | origin: :ai}
        ]
    }

    assert {:ok, %Goal{} = second} = Profiles.adopt_pack(scope, again)
    assert second.id != first.id

    skills = custom_skills(scope)
    assert map_size(skills) == 3
    # the same row, updated in place
    assert %{id: id, complexity: 1.2, prerequisites: []} = skills["u-glazing"]
    assert id == glazing.id
    assert skills["u-wedging-clay"].origin == :ai
    assert Profiles.get_profile(scope).active_goal.title == "Pottery, again"
  end

  test "an invalid pack returns its changeset and writes nothing", %{scope: scope} do
    goal_fixture(scope)
    before = Profiles.get_profile(scope).active_goal
    :ok = Profiles.subscribe(scope)

    [glazing_row, throwing_row, wedging_row] = pottery_pack().skills

    looped = %{
      pottery_pack()
      | skills: [glazing_row, throwing_row, %{wedging_row | requires: ["glazing"]}]
    }

    assert {:error, %Ecto.Changeset{data: %Pack{}} = changeset} =
             Profiles.adopt_pack(scope, looped)

    assert [message] = errors_on(changeset).skills
    assert message =~ "in a loop"
    assert Profiles.list_custom_skills(scope) == []
    assert Profiles.get_profile(scope).active_goal.id == before.id
    refute_received {:profile_changed, _user_id}
  end

  test "is :no_profile for a user without a profile" do
    scope = user_scope_fixture()

    assert {:error, :no_profile} = Profiles.adopt_pack(scope, pottery_pack())
    assert Profiles.list_custom_skills(scope) == []
  end

  # Years as a developer don't count in another field, on the path as in the
  # preview the learner checked (the profile fixture has 6 years: −10%).
  test "a pack goal is planned without the developer's experience, as previewed", %{
    scope: scope
  } do
    {:ok, preview} = Profiles.preview_pack(scope, pottery_pack(), @today)
    {:ok, _goal} = Profiles.adopt_pack(scope, pottery_pack())

    assert {:ok, %{experience_years: nil}} = Profiles.planning_input(scope, @today)
    assert {:ok, _path} = Paths.generate(scope, @today)

    steps = Paths.active_path(scope).steps

    assert Enum.map(steps, &{&1.skill_key, &1.est_minutes}) ==
             Enum.map(preview.plan.steps, &{&1.key, &1.minutes})

    assert Enum.map(steps, & &1.est_minutes) == [120, 720, 480]
    assert Enum.all?(steps, &(&1.experience_factor == 1.0))
  end
end
