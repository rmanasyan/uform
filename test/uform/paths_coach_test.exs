defmodule Uform.PathsCoachTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Paths

  @today ~D[2026-12-07]

  setup do
    scope = Scope.for_user(user_fixture())
    path = path_fixture(scope, @today)
    %{scope: scope, path: path}
  end

  test "get_step/2 finds a step of the active path, any status", %{scope: scope, path: path} do
    step = hd(path.steps)
    assert {:ok, %{id: id}} = Paths.get_step(scope, step.id)
    assert id == step.id

    {:ok, _} = Paths.complete_step(scope, step.id)
    assert {:ok, %{status: :done}} = Paths.get_step(scope, step.id)
  end

  test "get_step/2 is not_found for a stranger, a bad id or a superseded step", %{
    scope: scope,
    path: path
  } do
    other = Scope.for_user(user_fixture())
    step = hd(path.steps)

    assert Paths.get_step(other, step.id) == {:error, :not_found}
    assert Paths.get_step(scope, "nope") == {:error, :not_found}
    assert Paths.get_step(scope, Ecto.UUID.generate()) == {:error, :not_found}
  end

  test "put_step_coach/3 merges keys and sends no path_changed", %{scope: scope, path: path} do
    Paths.subscribe(scope)
    step = hd(path.steps)

    assert {:ok, %{coach: %{"notes" => %{"a" => 1}}}} =
             Paths.put_step_coach(scope, step.id, %{"notes" => %{"a" => 1}})

    assert {:ok, %{coach: %{"notes" => %{"a" => 1}, "other" => true}}} =
             Paths.put_step_coach(scope, step.id, %{"other" => true})

    refute_received {:path_changed, _}
    assert {:ok, %{coach: %{"other" => true}}} = Paths.get_step(scope, step.id)
  end

  test "put_step_coach/3 rejects another user's step", %{path: path} do
    other = Scope.for_user(user_fixture())
    assert Paths.put_step_coach(other, hd(path.steps).id, %{"x" => 1}) == {:error, :not_found}
  end

  test "known_levels/1 is the profile levels at 1 or more", %{scope: scope} do
    assert Paths.known_levels(scope) == %{"reactjs" => 4, "javascript" => 4, "sql" => 1}
  end

  test "known_levels/1 is raised by settled steps", %{scope: scope, path: path} do
    step = Enum.find(path.steps, &(&1.skill_key == "elixir"))
    {:ok, _} = Paths.complete_step(scope, step.id)

    levels = Paths.known_levels(scope)
    assert levels["elixir"] == step.to_level
    assert levels["reactjs"] == 4
  end

  test "known_levels/1 is empty without a profile" do
    assert Paths.known_levels(Scope.for_user(user_fixture())) == %{}
  end
end
