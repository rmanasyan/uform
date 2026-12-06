defmodule Uform.Coach.StepSyllabusCoachTest do
  use Uform.DataCase, async: true

  import Ecto.Query, only: [from: 2]
  import Mox
  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Coach
  alias Uform.Coach.{Result, StepSyllabus}
  alias Uform.LLM.Request
  alias Uform.LLMFixtures
  alias Uform.Paths
  alias Uform.Planning.Syllabus

  setup :verify_on_exit!

  setup do
    scope = Scope.for_user(user_fixture())
    path = path_fixture(scope, ~D[2026-12-07])
    profile = Uform.Profiles.get_profile(scope)

    big =
      path.steps
      |> Enum.filter(&(Syllabus.total_sessions(&1.est_minutes, profile.session_minutes) > 3))
      |> List.last()

    small =
      Enum.find(
        path.steps,
        &(Syllabus.total_sessions(&1.est_minutes, profile.session_minutes) <= 3)
      )

    %{scope: scope, path: path, big: big, small: small, profile: profile}
  end

  test "an answer is stored and returned :ai", %{scope: scope, big: big} do
    LLMFixtures.script_llm(self(), %{
      step_syllabus: fn %Request{} = request ->
        assert request.max_tokens == 2048
        assert request.effort == :low
        assert request.user_id == scope.user.id
        {:ok, LLMFixtures.response(:step_syllabus)}
      end
    })

    assert {:ok, %Result{status: :ai, value: %StepSyllabus{} = syllabus, model: model}} =
             Coach.step_syllabus(scope, big.id)

    assert length(syllabus.topics) == 5

    assert {:ok, %{coach: %{"syllabus" => stored}}} = Paths.get_step(scope, big.id)
    assert stored["model"] == model
    assert {:ok, _, _} = DateTime.from_iso8601(stored["at"])
    assert stored["topics"] == StepSyllabus.to_map(syllabus)["topics"]
  end

  test "a failure returns the stored syllabus as :cached with the reason", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{})
    {:ok, %Result{value: syllabus}} = Coach.step_syllabus(scope, big.id)

    LLMFixtures.script_llm(self(), %{step_syllabus: fn _ -> LLMFixtures.error(:overloaded) end})

    assert {:ok, %Result{status: :cached, reason: :overloaded, value: ^syllabus}} =
             Coach.step_syllabus(scope, big.id)

    assert {:ok, %Result{status: :cached, reason: :timeout, value: ^syllabus}} =
             Coach.step_syllabus_fallback(scope, big.id, :timeout)
  end

  test "a failure with nothing stored returns the standard phases as :fallback", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{step_syllabus: fn _ -> LLMFixtures.error(:timeout) end})

    assert {:ok, %Result{status: :fallback, reason: :timeout, value: syllabus}} =
             Coach.step_syllabus(scope, big.id)

    assert hd(syllabus.topics).title == "Getting started"
    assert {:ok, %{coach: coach}} = Paths.get_step(scope, big.id)
    assert coach == nil or not Map.has_key?(coach, "syllabus")
  end

  test ":throttled is a fallback with reason :throttled", %{scope: scope, big: big} do
    LLMFixtures.script_llm(self(), %{step_syllabus: fn _ -> LLMFixtures.error(:throttled) end})

    assert {:ok, %Result{status: :fallback, reason: :throttled}} =
             Coach.step_syllabus(scope, big.id)
  end

  test "a step of 3 sessions or fewer makes no call", %{scope: scope, small: small} do
    LLMFixtures.script_llm(self(), %{})

    assert {:ok, %Result{status: :cached, model: nil, value: %StepSyllabus{topics: [topic]}}} =
             Coach.step_syllabus(scope, small.id)

    assert topic.title == small.name
    assert topic.goal == "Get hands-on with #{small.name}."
    assert topic.sessions == 1
    assert topic.carry.from == "none"
    refute_received {:llm_call, :step_syllabus, _}

    assert {:ok, %{coach: %{"syllabus" => %{"model" => nil}}} = stored} =
             Paths.get_step(scope, small.id)

    assert %Result{status: :cached, value: %StepSyllabus{topics: [_]}} =
             Coach.cached_syllabus(stored)
  end

  test "the prompt carries the earlier steps' carry-overs", %{scope: scope, path: path, big: big} do
    earlier = Enum.find(path.steps, &(&1.position < big.position))

    {:ok, _} =
      Paths.put_step_coach_in(scope, earlier.id, ["notes"], %{
        "carries_over" => [%{"from" => "reactjs", "note" => "Props are like assigns."}]
      })

    test_pid = self()

    LLMFixtures.script_llm(test_pid, %{
      step_syllabus: fn %Request{prompt: prompt} ->
        send(test_pid, {:prompt, prompt})
        {:ok, LLMFixtures.response(:step_syllabus)}
      end
    })

    {:ok, %Result{status: :ai}} = Coach.step_syllabus(scope, big.id)
    assert_received {:prompt, prompt}
    assert prompt =~ "Props are like assigns."
  end

  test "another user's step is :not_found", %{big: big} do
    other = Scope.for_user(user_fixture())
    LLMFixtures.script_llm(self(), %{})

    assert Coach.step_syllabus(other, big.id) == {:error, :not_found}
    assert Coach.step_syllabus_fallback(other, big.id, :timeout) == {:error, :not_found}
    refute_received {:llm_call, _, _}
  end

  test "an answer for a step replanned away mid-call is still returned, unstored", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{
      step_syllabus: fn _ ->
        # the step goes away while the call is in flight (a replan)
        Uform.Repo.delete_all(from s in Uform.Paths.PathStep, where: s.id == ^big.id)
        {:ok, LLMFixtures.response(:step_syllabus)}
      end
    })

    assert {:ok, %Result{status: :ai, value: %StepSyllabus{}}} =
             Coach.step_syllabus(scope, big.id)

    assert {:error, :not_found} = Paths.get_step(scope, big.id)

    assert Enum.all?(Paths.active_path(scope).steps, fn step ->
             Coach.cached_syllabus(step) == nil
           end)
  end
end
