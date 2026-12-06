defmodule Uform.Coach.InterpretGoalTest do
  use Uform.DataCase, async: true

  import Mox
  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Coach
  alias Uform.Coach.Result
  alias Uform.LLM.{Mock, Request}
  alias Uform.LLMFixtures
  alias Uform.Profiles

  setup :verify_on_exit!

  setup do
    scope = Scope.for_user(user_fixture())
    profile_fixture(scope)
    %{scope: scope}
  end

  @text "I want to become an Elixir backend developer"

  test "an answer is :ai, asked with the PRD's limits and the user", %{scope: scope} do
    expect(Mock, :complete, fn %Request{} = request ->
      assert request.kind == :interpret_goal
      assert request.max_tokens == 2048
      assert request.effort == :low
      assert request.user_id == scope.user.id
      {:ok, LLMFixtures.response(:interpret_goal)}
    end)

    assert {:ok, %Result{status: :ai, reason: nil, value: value}} =
             Coach.interpret_goal(scope, @text)

    assert value.title == "Elixir backend developer"
  end

  test "a failure falls back to the keyword match with the reason", %{scope: scope} do
    expect(Mock, :complete, fn _ -> LLMFixtures.error(:timeout) end)

    assert {:ok, %Result{status: :fallback, reason: :timeout, value: value}} =
             Coach.interpret_goal(scope, @text)

    assert value.title == "Elixir Backend Developer"
    assert Enum.any?(value.skills, &(&1.key == "phoenix"))
  end

  test "an answer that fails validation falls back as invalid_output", %{scope: scope} do
    expect(Mock, :complete, fn _ ->
      response = LLMFixtures.response(:interpret_goal)

      {:ok,
       %{
         response
         | json: %{"kind" => "role", "title" => "x", "skills" => [], "unknown_terms" => []}
       }}
    end)

    assert {:ok, %Result{status: :fallback, reason: :invalid_output}} =
             Coach.interpret_goal(scope, @text)
  end

  test "no match and a failure gives a nil value", %{scope: scope} do
    expect(Mock, :complete, fn _ -> LLMFixtures.error(:overloaded) end)

    assert {:ok, %Result{status: :fallback, reason: :overloaded, value: nil}} =
             Coach.interpret_goal(scope, "asdf qwerty")
  end

  test "bad text makes no call", %{scope: scope} do
    expect(Mock, :complete, 0, fn _ -> flunk("no call expected") end)

    assert Coach.interpret_goal(scope, "") == {:error, :blank}
    assert Coach.interpret_goal(scope, "  ") == {:error, :blank}
    assert Coach.interpret_goal(scope, " hi ") == {:error, :blank}
    assert Coach.interpret_goal(scope, String.duplicate("a", 501)) == {:error, :too_long}
  end

  test "check_goal_text/1 trims and bounds" do
    assert Coach.check_goal_text("  abc  ") == {:ok, "abc"}
    assert Coach.check_goal_text("ab") == {:error, :blank}
    assert Coach.check_goal_text(String.duplicate("a", 500)) == {:ok, String.duplicate("a", 500)}
    assert Coach.check_goal_text(String.duplicate("a", 501)) == {:error, :too_long}
  end

  test "interpret_goal_fallback/3 builds the keyword result", %{scope: scope} do
    assert %Result{status: :fallback, reason: :unavailable, value: %{kind: :role}} =
             Coach.interpret_goal_fallback(scope, @text, :unavailable)
  end

  test "adopting an :ai result stores source :ai with origin :ai skills", %{scope: scope} do
    expect(Mock, :complete, fn _ -> {:ok, LLMFixtures.response(:interpret_goal)} end)
    {:ok, result} = Coach.interpret_goal(scope, @text)

    assert {:ok, goal} = Coach.adopt_goal(scope, result, @text)
    assert goal.source == :ai
    assert goal.description == @text
    assert goal.title == "Elixir backend developer"

    profile = Profiles.get_profile(scope)
    assert profile.active_goal.id == goal.id
    assert Enum.all?(profile.active_goal.goal_skills, &(&1.origin == :ai))
    assert length(profile.active_goal.goal_skills) == 6
  end

  test "adopting a fallback result stores source :keywords with origin :keywords", %{scope: scope} do
    result = Coach.interpret_goal_fallback(scope, @text, :timeout)

    assert {:ok, goal} = Coach.adopt_goal(scope, result, @text)
    assert goal.source == :keywords

    assert Enum.all?(
             Profiles.get_profile(scope).active_goal.goal_skills,
             &(&1.origin == :keywords)
           )
  end

  test "adopting a fallback without a match is an error", %{scope: scope} do
    result = Coach.interpret_goal_fallback(scope, "asdf qwerty", :timeout)
    assert {:error, :no_match} = Coach.adopt_goal(scope, result, "asdf qwerty")
  end
end
