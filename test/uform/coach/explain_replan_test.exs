defmodule Uform.Coach.ExplainReplanTest do
  use Uform.DataCase, async: true

  import Mox
  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Coach
  alias Uform.Coach.{ReplanExplanation, Result}
  alias Uform.LLM.{Mock, Request}
  alias Uform.LLMFixtures
  alias Uform.{Paths, Profiles}

  setup :verify_on_exit!

  @today ~D[2026-12-07]
  @fallback ["This version drops Docker.", "That's 4.5 h less study."]

  setup do
    scope = Scope.for_user(user_fixture())
    path_fixture(scope, @today)
    {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
    {:ok, v2} = Paths.generate(scope, @today)
    %{scope: scope, v2: v2}
  end

  defp answer(sentences) do
    LLMFixtures.response(:explain_replan)
    |> Map.put(:json, %{"sentences" => sentences})
    |> then(fn response ->
      {:ok, value} = ReplanExplanation.parse(response.json)
      %{response | value: value}
    end)
  end

  describe "ReplanExplanation.parse/1" do
    test "the fixture parses to three sentences" do
      assert {:ok, %{sentences: [_, _, _]}} =
               ReplanExplanation.parse(LLMFixtures.response(:explain_replan).json)
    end

    test "five sentences keep four, blanks go, and one sentence is enough" do
      assert {:ok, %{sentences: ["a.", "b.", "c.", "d."]}} =
               ReplanExplanation.parse(%{"sentences" => ["a.", " ", "b.", "c.", "d.", "e."]})

      assert {:ok, %{sentences: ["Only one."]}} =
               ReplanExplanation.parse(%{"sentences" => ["Only one."]})
    end

    test "each sentence is cut to 300 characters" do
      long = String.duplicate("word ", 100)
      assert {:ok, %{sentences: [one]}} = ReplanExplanation.parse(%{"sentences" => [long]})
      assert String.length(one) <= 300
    end

    test "nothing usable is rejected" do
      assert {:error, _} = ReplanExplanation.parse(%{"sentences" => []})
      assert {:error, _} = ReplanExplanation.parse(%{"sentences" => ["  ", ""]})
      assert {:error, _} = ReplanExplanation.parse(%{})
      assert {:error, _} = ReplanExplanation.parse("text")
    end
  end

  test "an answer is :ai, stored on the version, asked with the PRD's limits", %{
    scope: scope,
    v2: v2
  } do
    expect(Mock, :complete, fn %Request{} = request ->
      assert request.kind == :explain_replan
      assert request.max_tokens == 1024
      assert request.effort == :low
      assert request.user_id == scope.user.id
      assert request.prompt =~ "Docker"
      {:ok, LLMFixtures.response(:explain_replan)}
    end)

    assert {:ok, %Result{status: :ai, value: [_, _, _] = sentences, reason: nil}} =
             Coach.explain_replan(scope, v2.id, @fallback)

    assert {:ok,
            %{coach: %{"explanation" => ^sentences, "model" => "claude-opus-5-5", "at" => at}}} =
             Paths.get_version(scope, v2.id)

    assert {:ok, _, _} = DateTime.from_iso8601(at)
  end

  test "five sentences from the model keep four", %{scope: scope, v2: v2} do
    expect(Mock, :complete, fn _ ->
      {:ok, answer(~w(One. Two. Three. Four. Five.))}
    end)

    assert {:ok, %Result{status: :ai, value: ["One.", "Two.", "Three.", "Four."]}} =
             Coach.explain_replan(scope, v2.id, @fallback)
  end

  test "a failure with nothing stored gives the caller's fallback, never stored", %{
    scope: scope,
    v2: v2
  } do
    expect(Mock, :complete, fn _ -> LLMFixtures.error(:timeout) end)

    assert {:ok, %Result{status: :fallback, value: @fallback, reason: :timeout}} =
             Coach.explain_replan(scope, v2.id, @fallback)

    assert {:ok, %{coach: nil}} = Paths.get_version(scope, v2.id)
  end

  test "a failure with a stored explanation shows it as :cached with the reason", %{
    scope: scope,
    v2: v2
  } do
    {:ok, _} =
      Paths.put_path_coach(scope, v2.id, %{"explanation" => ["Saved one."], "model" => "m"})

    expect(Mock, :complete, fn _ -> LLMFixtures.error(:overloaded) end)

    assert {:ok, %Result{status: :cached, value: ["Saved one."], reason: :overloaded}} =
             Coach.explain_replan(scope, v2.id, @fallback)
  end

  test "cached_explanation/1 reads the stored sentences, and nil without them", %{
    scope: scope,
    v2: v2
  } do
    assert Coach.cached_explanation(v2) == nil
    {:ok, path} = Paths.put_path_coach(scope, v2.id, %{"explanation" => ["Hi."], "model" => "m"})

    assert %Result{status: :cached, value: ["Hi."], reason: nil, model: "m"} =
             Coach.cached_explanation(path)
  end

  test "another user's version, and a version with no diff, are :not_found", %{
    scope: scope,
    v2: v2
  } do
    other = Scope.for_user(user_fixture())
    assert {:error, :not_found} = Coach.explain_replan(other, v2.id, @fallback)
    assert {:error, :not_found} = Paths.get_version(other, v2.id)
    assert {:error, :not_found} = Paths.put_path_coach(other, v2.id, %{"a" => 1})
    assert {:error, :not_found} = Paths.get_version(scope, "not-a-uuid")

    [v1] = Enum.filter(Paths.list_versions(scope), &(&1.version == 1))
    assert {:error, :not_found} = Coach.explain_replan(scope, v1.id, @fallback)
  end
end
