defmodule Uform.ProfilesGoalCarryTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Planning.Target
  alias Uform.Profiles

  setup do
    scope = Scope.for_user(user_fixture())
    profile_fixture(scope)
    %{scope: scope}
  end

  defp rows(scope),
    do: Map.new(Profiles.get_profile(scope).active_goal.goal_skills, &{&1.skill_key, &1})

  test "a skill the learner added survives a template change", %{scope: scope} do
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _} = Profiles.add_goal_skill(scope, "graphql", 2)
    {:ok, _} = Profiles.set_goal_from_template(scope, "frontend-developer")

    assert %{origin: :user, target_level: 2, excluded: false} = rows(scope)["graphql"]
  end

  test "an exclusion does not carry over", %{scope: scope} do
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
    {:ok, _} = Profiles.set_goal_from_template(scope, "fullstack-typescript-developer")

    assert %{excluded: false, origin: :template} = rows(scope)["docker"]
  end

  test "the new goal's own target wins over an added level", %{scope: scope} do
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _} = Profiles.add_goal_skill(scope, "postgresql", 4)
    {:ok, _} = Profiles.set_goal_from_template(scope, "fullstack-typescript-developer")

    assert %{target_level: 2, origin: :template} = rows(scope)["postgresql"]
  end

  test "set_goal/3 carries too, and a carried row keeps its importance", %{scope: scope} do
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _} = Profiles.add_goal_skill(scope, "graphql", 3)

    attrs = %{kind: :project, title: "Ship it", description: "d", source: :ai}
    {:ok, _} = Profiles.set_goal(scope, attrs, [%Target{key: "elixir", level: 3, origin: :ai}])

    assert %{origin: :user, target_level: 3, importance: :core} = rows(scope)["graphql"]
    assert %{origin: :ai} = rows(scope)["elixir"]
  end

  test "only the active goal's rows are read: carries chain across changes", %{scope: scope} do
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _} = Profiles.add_goal_skill(scope, "graphql", 2)
    {:ok, _} = Profiles.set_goal_from_template(scope, "frontend-developer")
    {:ok, _} = Profiles.set_goal_from_template(scope, "fullstack-typescript-developer")

    assert %{origin: :user} = rows(scope)["graphql"]
  end
end
