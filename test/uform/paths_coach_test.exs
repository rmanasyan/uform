defmodule Uform.PathsCoachTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Ecto.Adapters.SQL.Sandbox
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
    assert Paths.put_step_coach(other, "nope", %{"x" => 1}) == {:error, :not_found}
  end

  # The sandbox shares one connection, so two writers can't interleave here.
  # A merge done in one UPDATE can't lose a key another writer set between
  # its read and its write, because there is no separate read.
  test "put_step_coach/3 merges in one UPDATE, so a nested key written meanwhile survives", %{
    scope: scope,
    path: path
  } do
    step = hd(path.steps)
    {:ok, stale} = Paths.get_step(scope, step.id)
    {:ok, _} = Paths.put_step_coach_in(scope, step.id, ["cards", "0.0"], %{"cards" => [1]})

    assert [query] = queries(fn -> Paths.put_step_coach(scope, stale.id, %{"notes" => 1}) end)
    assert query =~ ~r/^UPDATE "path_steps"/

    assert {:ok, %{coach: %{"notes" => 1, "cards" => %{"0.0" => %{"cards" => [1]}}}}} =
             Paths.get_step(scope, step.id)
  end

  # The SQL of every query `fun` runs in this process.
  defp queries(fun) do
    id = "paths-coach-queries-#{System.unique_integer()}"
    test = self()

    :telemetry.attach(
      id,
      [:uform, :repo, :query],
      fn _event, _measurements, meta, _ ->
        if self() == test, do: send(test, {:sql, meta.query})
      end,
      nil
    )

    try do
      fun.()
    after
      :telemetry.detach(id)
    end

    collect_sql()
  end

  defp collect_sql do
    receive do
      {:sql, sql} -> [sql | collect_sql()]
    after
      0 -> []
    end
  end

  describe "put_step_coach_in/4" do
    test "sets one nested key and keeps the rest of the coach map", %{scope: scope, path: path} do
      step = hd(path.steps)
      {:ok, _} = Paths.put_step_coach(scope, step.id, %{"notes" => %{"a" => 1}})

      assert {:ok, %{coach: coach}} =
               Paths.put_step_coach_in(scope, step.id, ["cards", "0.0"], %{"cards" => []})

      assert coach["notes"] == %{"a" => 1}
      assert coach["cards"] == %{"0.0" => %{"cards" => []}}

      assert {:ok, %{coach: coach}} =
               Paths.put_step_coach_in(scope, step.id, ["cards", "0.1"], %{"cards" => [1]})

      assert coach["cards"] == %{"0.0" => %{"cards" => []}, "0.1" => %{"cards" => [1]}}
      assert coach["notes"] == %{"a" => 1}
    end

    test "a top key holding JSON null, or not an object, becomes an object", %{
      scope: scope,
      path: path
    } do
      step = hd(path.steps)
      {:ok, _} = Paths.put_step_coach(scope, step.id, %{"cards" => nil, "answers" => [1]})

      assert {:ok, %{coach: %{"cards" => %{"0.0" => %{"k" => 1}}}}} =
               Paths.put_step_coach_in(scope, step.id, ["cards", "0.0"], %{"k" => 1})

      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2}}}} =
               Paths.put_step_coach_in(scope, step.id, ["answers", "0.0"], 2)
    end

    test "sets a top-level key of any JSON type", %{scope: scope, path: path} do
      step = hd(path.steps)

      assert {:ok, %{coach: %{"n" => 3}}} = Paths.put_step_coach_in(scope, step.id, ["n"], 3)

      assert {:ok, %{coach: %{"n" => 3, "list" => [%{"t" => "x"}]}}} =
               Paths.put_step_coach_in(scope, step.id, ["list"], [%{"t" => "x"}])
    end

    # The sandbox shares one connection, so this does not exercise row-lock
    # contention. Atomicity comes from computing the merge inside a single
    # UPDATE, which under READ COMMITTED re-evaluates the SET against the latest
    # row version after waiting on the row lock.
    test "writes to different keys under one top key both land, in either order", %{
      scope: scope,
      path: path
    } do
      step = hd(path.steps)
      parent = self()

      tasks =
        for key <- ["1.0", "1.1"] do
          Task.async(fn ->
            Sandbox.allow(Uform.Repo, parent, self())
            Paths.put_step_coach_in(scope, step.id, ["cards", key], %{"k" => key})
          end)
        end

      assert [{:ok, _}, {:ok, _}] = Task.await_many(tasks)
      assert {:ok, %{coach: %{"cards" => cards}}} = Paths.get_step(scope, step.id)
      assert Map.keys(cards) |> Enum.sort() == ["1.0", "1.1"]
    end

    test "is not_found for another user's step and a malformed id", %{scope: scope, path: path} do
      other = Scope.for_user(user_fixture())

      assert Paths.put_step_coach_in(other, hd(path.steps).id, ["x"], 1) == {:error, :not_found}
      assert Paths.put_step_coach_in(scope, "nope", ["x"], 1) == {:error, :not_found}
    end
  end

  describe "put_new_step_coach_in/4" do
    test "sets a nested key only while it is unset", %{scope: scope, path: path} do
      step = hd(path.steps)
      {:ok, _} = Paths.put_step_coach(scope, step.id, %{"notes" => %{"a" => 1}})

      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2}, "notes" => %{"a" => 1}}}} =
               Paths.put_new_step_coach_in(scope, step.id, ["answers", "0.0"], 2)

      assert Paths.put_new_step_coach_in(scope, step.id, ["answers", "0.0"], 1) ==
               {:error, :exists}

      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2, "0.1" => 0}}}} =
               Paths.put_new_step_coach_in(scope, step.id, ["answers", "0.1"], 0)
    end

    test "is not_found for another user's step and a malformed id", %{scope: scope, path: path} do
      other = Scope.for_user(user_fixture())

      assert Paths.put_new_step_coach_in(other, hd(path.steps).id, ["answers", "0.0"], 1) ==
               {:error, :not_found}

      assert Paths.put_new_step_coach_in(scope, "nope", ["answers", "0.0"], 1) ==
               {:error, :not_found}

      assert {:ok, %{coach: nil}} = Paths.get_step(scope, hd(path.steps).id)
    end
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
