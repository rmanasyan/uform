defmodule Uform.Coach.TopicCardsTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Prompts, Requests, TopicCards}
  alias Uform.LLMFixtures
  alias Uform.Paths.PathStep

  @kinds [:try, :practise, :practise, :use]

  defp card(attrs \\ %{}) do
    check =
      Map.merge(
        %{
          "question" => "Which?",
          "choices" => ["a", "b", "c"],
          "answer" => 1,
          "why" => "Because."
        },
        Map.get(attrs, "check", %{})
      )

    %{"idea" => "Idea.", "task" => "Task.", "doc_url" => ""}
    |> Map.merge(attrs)
    |> Map.put("check", check)
  end

  defp parse(cards, kinds \\ [:try]), do: TopicCards.parse(%{"cards" => cards}, kinds)

  defp fixture do
    {:ok, cards} = TopicCards.parse(LLMFixtures.response(:topic_cards).json, @kinds)
    cards
  end

  test "parses the fixture with kinds [:try, :practise, :practise, :use]" do
    assert %{cards: cards} = fixture()
    assert Enum.map(cards, & &1.kind) == @kinds
    assert Enum.all?(cards, &(length(&1.check.choices) in 3..4))
    assert cards |> Enum.map(& &1.check.answer) |> Enum.uniq() |> length() > 1
    assert Enum.any?(cards, &String.starts_with?(&1.doc_url, "https://hexdocs.pm/"))
  end

  test "fewer cards than kinds is an error; extra cards are trimmed" do
    assert {:error, _} = parse([card()], [:try, :use])
    assert {:ok, %{cards: [%{kind: :try}]}} = parse([card(), card()], [:try])
    assert {:error, _} = TopicCards.parse("nope", [:try])
  end

  test "fewer than 3 choices is an error; blanks are dropped and more than 4 are trimmed" do
    assert {:error, _} = parse([card(%{"check" => %{"choices" => ["a", "b"], "answer" => 0}})])

    assert {:error, _} =
             parse([card(%{"check" => %{"choices" => ["a", " ", "b"], "answer" => 0}})])

    assert {:ok, %{cards: [%{check: check}]}} =
             parse([
               card(%{"check" => %{"choices" => ["a", "", "b", "c", "d", "e"], "answer" => 3}})
             ])

    assert check.choices == ["a", "b", "c", "d"]
    assert check.answer == 2
  end

  test "an answer on a trimmed choice is an error" do
    assert {:error, _} =
             parse([card(%{"check" => %{"choices" => ~w(a b c d e), "answer" => 4}})])
  end

  test "duplicate choices are an error, ignoring case and whitespace" do
    assert {:error, _} =
             parse([card(%{"check" => %{"choices" => ["Yes", "b", " yes "], "answer" => 0}})])
  end

  test "an out-of-range answer is an error" do
    for answer <- [3, -1, "1", nil] do
      assert {:error, _} = parse([card(%{"check" => %{"answer" => answer}})])
    end
  end

  test "a blank idea or task is an error; an empty doc_url is not" do
    assert {:error, _} = parse([card(%{"idea" => ""})])
    assert {:error, _} = parse([card(%{"task" => "   "})])
    assert {:error, _} = parse([card(%{"idea" => nil})])
    assert {:ok, %{cards: [%{doc_url: ""}]}} = parse([card(%{"doc_url" => ""})])
  end

  test "a card without a check is an error" do
    assert {:error, _} = parse([Map.delete(card(), "check")])
  end

  test "an off-list doc_url becomes empty" do
    assert {:ok, %{cards: [%{doc_url: ""}]}} =
             parse([card(%{"doc_url" => "https://evil.example/x"})])

    assert {:ok, %{cards: [%{doc_url: "https://hexdocs.pm/ecto"}]}} =
             parse([card(%{"doc_url" => " https://hexdocs.pm/ecto "})])
  end

  test "long text is clamped to the caps" do
    long = String.duplicate("word ", 100)
    check = %{"question" => long, "choices" => [long, "b", "c"], "why" => long}

    assert {:ok, %{cards: [c]}} =
             parse([card(%{"idea" => long, "task" => long, "check" => check})])

    assert String.length(c.idea) <= 180
    assert String.length(c.task) <= 260
    assert String.length(c.check.question) <= 140
    assert String.length(hd(c.check.choices)) <= 80
    assert String.length(c.check.why) <= 180
  end

  test "the schema is closed, has no kind, and puts the check last" do
    json = Jason.encode!(TopicCards.json_schema())
    schema = Jason.decode!(json)
    refute json =~ ~s("kind")

    card = schema["properties"]["cards"]["items"]
    assert card["additionalProperties"] == false
    assert card["properties"] |> Map.keys() |> Enum.sort() == ~w(check doc_url idea task)

    check = card["properties"]["check"]

    assert check["properties"]["choices"] ==
             %{"type" => "array", "items" => %{"type" => "string"}}

    assert check["properties"]["answer"] == %{"type" => "integer"}

    at = fn name -> json |> :binary.match(~s("#{name}":)) |> elem(0) end
    order = Enum.map(~w(idea task doc_url check question choices answer why), at)
    assert order == Enum.sort(order)
  end

  describe "shuffle_choices/2" do
    defp answer_text(card), do: Enum.at(card.check.choices, card.check.answer)

    test "keeps the right answer's text right and is stable for a seed" do
      cards = fixture()
      shuffled = TopicCards.shuffle_choices(cards, 7)

      assert shuffled == TopicCards.shuffle_choices(cards, 7)

      for {before, after_} <- Enum.zip(cards.cards, shuffled.cards) do
        assert answer_text(before) == answer_text(after_)
        assert Enum.sort(before.check.choices) == Enum.sort(after_.check.choices)
      end
    end

    test "some seed spreads the answers over different indexes" do
      cards = fixture()

      assert Enum.any?(1..10, fn seed ->
               indexes =
                 TopicCards.shuffle_choices(cards, seed).cards |> Enum.map(& &1.check.answer)

               length(Enum.uniq(indexes)) >= 2
             end)
    end

    test "leaves a card without a check alone" do
      cards = %TopicCards{cards: [struct!(TopicCards.Card, kind: :try, idea: "i", task: "t")]}
      assert TopicCards.shuffle_choices(cards, 1) == cards
    end
  end

  test "load(to_map(x)) == x" do
    cards = fixture()
    map = TopicCards.to_map(cards)

    assert map == map |> Jason.encode!() |> Jason.decode!()
    assert TopicCards.load(map) == cards
    assert TopicCards.load(%{}) == %TopicCards{cards: []}
  end

  test "where a batch was dealt survives to_map and load" do
    cards = %{fixture() | first: 3, topic: "Joins"}
    map = TopicCards.to_map(cards)

    assert %{"first" => 3, "topic" => "Joins"} = map
    assert TopicCards.load(map |> Jason.encode!() |> Jason.decode!()) == cards
    # stored before batches were placed
    assert %TopicCards{first: nil, topic: nil} =
             TopicCards.load(Map.drop(map, ["first", "topic"]))
  end

  describe "card_at/4" do
    test "reads a placed batch by the card's place in the topic" do
      cards = %{fixture() | first: 3, topic: "Joins"}
      [_, second | _] = cards.cards

      assert TopicCards.card_at(cards, "Joins", 4, 0) == {:ok, second}

      for {title, card} <- [{"Joins", 2}, {"Joins", 7}, {"Indexes", 4}] do
        assert TopicCards.card_at(cards, title, card, 1) == :not_dealt
      end
    end

    test "reads a batch stored before placement at its place in the batch" do
      cards = fixture()
      [_, second | _] = cards.cards

      assert TopicCards.card_at(cards, "Anything", 9, 1) == {:ok, second}
      assert TopicCards.card_at(cards, "Anything", 9, 4) == :short
    end
  end

  test "a card with no check survives to_map and load" do
    cards = %TopicCards{
      cards: [struct!(TopicCards.Card, kind: :use, idea: "i", task: "t", doc_url: "")]
    }

    assert TopicCards.load(TopicCards.to_map(cards)) == cards
  end

  describe "the prompt and request" do
    @step %PathStep{
      skill_key: "liveview",
      name: "Phoenix LiveView",
      from_level: 0,
      to_level: 2,
      discount: 0.35,
      transfer_from: nil,
      transfer_note: nil
    }

    @context %{
      titles: ["Components", "Events"],
      topic: 1,
      goal: "Send a <b>click</b> to the server.",
      carry: "Props map onto assigns.",
      kinds: [:practise, :use],
      first_card: 2,
      topic_sessions: 4,
      session_minutes: 20,
      earlier_tasks: ["Write a counter <script>"]
    }

    test "names the topic, the earlier tasks and the session length" do
      %{system: system, prompt: prompt} = Prompts.topic_cards(@step, @context)

      assert prompt =~ "Events"
      assert prompt =~ "Send a bclick/b to the server."
      assert prompt =~ "<earlier_tasks>\nWrite a counter script\n</earlier_tasks>"
      assert prompt =~ "20 minutes"
      assert prompt =~ "Props map onto assigns."
      assert system =~ "exactly 2 cards"
      assert system =~ "17 minutes"
      assert system =~ "hexdocs.pm"
      assert system =~ "<earlier_tasks>"
    end

    test "Requests.topic_cards/2 carries the limits and parses by kinds" do
      request = Requests.topic_cards(@step, @context)

      assert request.kind == :topic_cards
      assert request.max_tokens == 2048
      assert request.effort == :low

      assert {:ok, %{cards: [%{kind: :practise}, %{kind: :use}]}} =
               request.parse.(%{"cards" => [card(), card()]})

      assert {:error, _} = request.parse.(%{"cards" => [card()]})
    end
  end
end
