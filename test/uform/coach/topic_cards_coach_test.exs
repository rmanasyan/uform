defmodule Uform.Coach.TopicCardsCoachTest do
  use Uform.DataCase, async: true

  import Mox
  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Coach
  alias Uform.Coach.{Result, StepSyllabus, TopicCards}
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
      |> Enum.filter(&(Syllabus.total_sessions(&1.est_minutes, profile.session_minutes) > 5))
      |> List.last()

    # One topic that takes the whole step, so it has several batches.
    syllabus = %StepSyllabus{
      topics: [
        struct!(StepSyllabus.Topic,
          title: "Everything",
          goal: "Learn it all.",
          sessions: 1,
          carry: struct!(StepSyllabus.Topic.Carry, from: "reactjs", note: "Props are assigns.")
        )
      ]
    }

    {:ok, _} =
      Paths.put_step_coach_in(
        scope,
        big.id,
        ["syllabus"],
        Map.merge(StepSyllabus.to_map(syllabus), %{"model" => "m", "at" => "2026-12-06T00:00:00Z"})
      )

    %{scope: scope, path: path, big: big}
  end

  test "cards are shuffled, stored under their batch key and returned :ai", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{
      topic_cards: fn %Request{} = request ->
        assert request.max_tokens == 2048
        assert request.effort == :low
        assert request.user_id == scope.user.id
        {:ok, LLMFixtures.response(:topic_cards)}
      end
    })

    assert {:ok, %Result{status: :ai, value: %TopicCards{cards: cards}, model: model}} =
             Coach.topic_cards(scope, big.id, 0, 0)

    assert [_ | _] = cards

    assert {:ok, %{coach: %{"cards" => %{"0.0" => stored}}} = stored_step} =
             Paths.get_step(scope, big.id)

    assert stored["model"] == model
    assert {:ok, _, _} = DateTime.from_iso8601(stored["at"])
    assert length(stored["cards"]) == length(cards)
    # where the batch sits: its first card's place in the topic, and the topic
    assert stored["first"] == 0
    assert stored["topic"] == "Everything"

    right = [
      "A change to an assign the template uses",
      "Assigns on the socket",
      "Compile-time warnings for wrong or missing values",
      "Each piece can be reused and changed on its own"
    ]

    for {card, expected} <- Enum.zip(stored["cards"], right) do
      assert Enum.at(card["check"]["choices"], card["check"]["answer"]) == expected
    end

    assert %Result{status: :cached, value: %TopicCards{cards: ^cards}, model: ^model} =
             Coach.cached_cards(stored_step, 0, 0)

    assert Coach.cached_cards(stored_step, 0, 1) == nil
  end

  test "a later batch is placed at its first card", %{scope: scope, big: big} do
    LLMFixtures.script_llm(self(), %{})
    minutes = Uform.Profiles.get_profile(scope).session_minutes
    [size | _] = big.est_minutes |> Syllabus.total_sessions(minutes) |> Syllabus.batches()

    assert {:ok, %Result{status: :ai, value: %TopicCards{first: ^size, topic: "Everything"}}} =
             Coach.topic_cards(scope, big.id, 0, 1)

    assert {:ok, %{coach: %{"cards" => %{"0.1" => %{"first" => ^size, "topic" => "Everything"}}}}} =
             Paths.get_step(scope, big.id)
  end

  test "a failure doesn't return a batch stored for another topic", %{scope: scope, big: big} do
    LLMFixtures.script_llm(self(), %{})
    {:ok, _} = Coach.topic_cards(scope, big.id, 0, 0)
    {:ok, %{coach: %{"cards" => %{"0.0" => stored}}}} = Paths.get_step(scope, big.id)

    {:ok, _} =
      Paths.put_step_coach_in(scope, big.id, ["cards", "0.0"], %{stored | "topic" => "Other"})

    LLMFixtures.script_llm(self(), %{topic_cards: fn _ -> LLMFixtures.error(:overloaded) end})

    assert {:ok,
            %Result{
              status: :fallback,
              reason: :overloaded,
              value: %TopicCards{first: 0, topic: "Everything", cards: [%{check: nil} | _]}
            }} = Coach.topic_cards(scope, big.id, 0, 0)
  end

  test "the prompt lists this topic's earlier tasks", %{scope: scope, big: big} do
    test_pid = self()

    LLMFixtures.script_llm(test_pid, %{
      topic_cards: fn %Request{prompt: prompt} ->
        send(test_pid, {:prompt, prompt})
        {:ok, LLMFixtures.response(:topic_cards)}
      end
    })

    {:ok, %Result{status: :ai, value: first}} = Coach.topic_cards(scope, big.id, 0, 0)
    assert_received {:prompt, _first_prompt}

    {:ok, %Result{status: :ai}} = Coach.topic_cards(scope, big.id, 0, 1)
    assert_received {:prompt, prompt}

    assert prompt =~ hd(first.cards).task
    assert prompt =~ "Props are assigns."
  end

  test "a failure returns the stored batch as :cached with the reason", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{})
    {:ok, %Result{value: cards}} = Coach.topic_cards(scope, big.id, 0, 0)

    LLMFixtures.script_llm(self(), %{topic_cards: fn _ -> LLMFixtures.error(:overloaded) end})

    assert {:ok, %Result{status: :cached, reason: :overloaded, value: ^cards}} =
             Coach.topic_cards(scope, big.id, 0, 0)

    assert {:ok, %Result{status: :cached, reason: :timeout, value: ^cards}} =
             Coach.topic_cards_fallback(scope, big.id, 0, 0, :timeout)
  end

  test "a failure with nothing stored is the standard session as :fallback", %{
    scope: scope,
    big: big
  } do
    LLMFixtures.script_llm(self(), %{topic_cards: fn _ -> LLMFixtures.error(:throttled) end})

    assert {:ok,
            %Result{
              status: :fallback,
              reason: :throttled,
              value: %TopicCards{cards: cards, first: 0, topic: "Everything"}
            }} = Coach.topic_cards(scope, big.id, 0, 0)

    assert [%{kind: :try, check: nil, doc_url: "", idea: "Learn it all."} | _] = cards
    # the coach's topic, mid-sentence in lower case
    assert hd(cards).task =~ "the pages on everything in the official"
    assert {:ok, %{coach: coach}} = Paths.get_step(scope, big.id)
    assert coach["cards"] == nil
  end

  test "no stored syllabus makes no call and is :fallback", %{scope: scope, path: path, big: big} do
    other = Enum.find(path.steps, &(&1.id != big.id))
    LLMFixtures.script_llm(self(), %{})

    assert {:ok,
            %Result{status: :fallback, reason: :unavailable, value: %TopicCards{cards: [_ | _]}}} =
             Coach.topic_cards(scope, other.id, 0, 0)

    refute_received {:llm_call, :topic_cards, _}
  end

  test "an invalid answer (2 choices) is :fallback with :invalid_output", %{
    scope: scope,
    big: big
  } do
    two_choices = %{
      "cards" =>
        for _ <- 1..4 do
          %{
            "idea" => "i",
            "task" => "t",
            "doc_url" => "",
            "check" => %{"question" => "q", "choices" => ["a", "b"], "answer" => 0, "why" => "w"}
          }
        end
    }

    LLMFixtures.script_llm(self(), %{
      topic_cards: fn _ -> {:ok, %{LLMFixtures.response(:topic_cards) | json: two_choices}} end
    })

    assert {:ok, %Result{status: :fallback, reason: :invalid_output}} =
             Coach.topic_cards(scope, big.id, 0, 0)
  end

  test "a batch beyond the topics is clamped to the last one", %{scope: scope, big: big} do
    LLMFixtures.script_llm(self(), %{})

    assert {:ok, %Result{status: :ai}} = Coach.topic_cards(scope, big.id, 9, 9)
    assert {:ok, %{coach: %{"cards" => cards}}} = Paths.get_step(scope, big.id)
    assert [key] = Map.keys(cards)
    assert key =~ ~r/^0\.\d+$/
  end

  describe "record_answer/5" do
    setup %{scope: scope, big: big} do
      LLMFixtures.script_llm(self(), %{})
      {:ok, %Result{status: :ai}} = Coach.topic_cards(scope, big.id, 0, 0)
      :ok
    end

    test "stores the first pick and refuses a second with :answered", %{scope: scope, big: big} do
      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2}}}} =
               Coach.record_answer(scope, big.id, 0, 0, 2)

      assert Coach.record_answer(scope, big.id, 0, 0, 1) == {:error, :answered}
      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2}}}} = Paths.get_step(scope, big.id)

      assert {:ok, %{coach: %{"answers" => %{"0.0" => 2, "0.1" => 0}}}} =
               Coach.record_answer(scope, big.id, 0, 1, 0)
    end

    test "refuses an index out of range with :bad_choice", %{scope: scope, big: big} do
      assert Coach.record_answer(scope, big.id, 0, 0, 9) == {:error, :bad_choice}
      assert Coach.record_answer(scope, big.id, 0, 0, -1) == {:error, :bad_choice}
      assert {:ok, %{coach: coach}} = Paths.get_step(scope, big.id)
      assert coach["answers"] == nil
    end

    test "refuses a card with nothing stored with :bad_choice", %{scope: scope, big: big} do
      assert Coach.record_answer(scope, big.id, 0, 4, 0) == {:error, :bad_choice}
    end

    test "refuses a card whose batch was dealt for another topic", %{scope: scope, big: big} do
      {:ok, %{coach: %{"cards" => %{"0.0" => stored}}}} = Paths.get_step(scope, big.id)

      {:ok, _} =
        Paths.put_step_coach_in(scope, big.id, ["cards", "0.0"], %{stored | "topic" => "Other"})

      assert Coach.record_answer(scope, big.id, 0, 0, 0) == {:error, :bad_choice}
    end

    test "checks the pick against the card at its place in the topic", %{scope: scope, big: big} do
      minutes = Uform.Profiles.get_profile(scope).session_minutes
      [size | _] = big.est_minutes |> Syllabus.total_sessions(minutes) |> Syllabus.batches()

      # batch 1 dealt one card early (another cut): card `size` is its second,
      # the one with three choices
      card = fn choices ->
        %{
          "kind" => "practise",
          "idea" => "i",
          "task" => "t",
          "doc_url" => "",
          "check" => %{"question" => "q", "choices" => choices, "answer" => 0, "why" => "w"}
        }
      end

      batch = %{
        "cards" => [card.(~w(a b c d)), card.(~w(a b c)), card.(~w(a b c d))],
        "first" => size - 1,
        "topic" => "Everything"
      }

      {:ok, _} = Paths.put_step_coach_in(scope, big.id, ["cards", "0.1"], batch)

      assert Coach.record_answer(scope, big.id, 0, size, 3) == {:error, :bad_choice}
      assert {:ok, _} = Coach.record_answer(scope, big.id, 0, size, 2)
    end

    test "another user's step is :not_found", %{big: big} do
      other = Scope.for_user(user_fixture())
      LLMFixtures.script_llm(self(), %{})

      assert Coach.topic_cards(other, big.id, 0, 0) == {:error, :not_found}
      assert Coach.topic_cards_fallback(other, big.id, 0, 0, :timeout) == {:error, :not_found}
      assert Coach.record_answer(other, big.id, 0, 0, 0) == {:error, :not_found}
    end
  end
end
