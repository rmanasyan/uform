defmodule UformWeb.SessionCardsTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Fallback, Result, StepSyllabus, TopicCards}
  alias Uform.Paths.PathStep
  alias UformWeb.SessionCards

  # A 200-minute step at 20-minute sessions: 10 sessions in three topics of
  # 3, 5 and 2. Topic 0 is one batch of 3, topic 1 batches of 3 and 2, topic 2
  # one batch of 2. Sessions 0–2 are topic 0, 3–7 topic 1 (6 and 7 in its
  # second batch), 8–9 topic 2.
  @minutes 20
  @current %PathStep{id: "a", name: "Elixir", est_minutes: 200, coach: nil}
  @next %PathStep{id: "b", name: "Phoenix", est_minutes: 100, coach: nil}

  defp syllabus do
    %StepSyllabus{
      topics:
        for {title, sessions} <- [{"Basics", 3}, {"Pattern matching", 5}, {"Processes", 2}] do
          struct!(StepSyllabus.Topic,
            title: title,
            goal: "Learn #{title}.",
            sessions: sessions,
            carry: struct!(StepSyllabus.Topic.Carry, from: "none", note: "")
          )
        end
    }
  end

  defp ai(value), do: %Result{status: :ai, value: value, model: "m"}

  # A batch of cards whose ideas name their place, each answered by choice 1.
  defp batch(first, count) do
    %TopicCards{
      cards:
        for n <- first..(first + count - 1) do
          struct!(TopicCards.Card,
            kind: :practise,
            idea: "Idea #{n}.",
            task: "Task #{n}.",
            doc_url: "",
            check:
              struct!(TopicCards.Card.Check,
                question: "Question #{n}?",
                choices: ["No", "Yes", "Maybe"],
                answer: 1,
                why: "Because."
              )
          )
        end
    }
  end

  # A batch as the coach deals it now: from card `first` of the topic `title`.
  defp placed(%TopicCards{} = cards, first, title), do: %{cards | first: first, topic: title}

  defp stored(step, coach), do: %{step | coach: coach}

  # minutes still to study for session number `n` (from 0)
  defp at(step, n), do: step.est_minutes - n * @minutes

  defp wanted(current, n, next, next_n, syllabi, cards) do
    SessionCards.wanted(
      current,
      at(current, n),
      next,
      next && at(next, next_n),
      @minutes,
      syllabi,
      cards
    )
  end

  describe "wanted/7" do
    test "wanted asks for the syllabus first" do
      assert wanted(@current, 0, @next, 0, %{}, %{}) == [{:syllabus, "a"}, {:syllabus, "b"}]
      assert wanted(@current, 4, nil, nil, %{}, %{}) == [{:syllabus, "a"}]
    end

    test "then the current batch and the next" do
      syllabi = %{"a" => ai(syllabus())}

      # session 4: topic 1, card 1, in its first batch
      assert wanted(@current, 4, nil, nil, syllabi, %{}) == [
               {:cards, "a", 1, 0},
               {:cards, "a", 1, 1}
             ]

      # session 2, topic 0's last card: the next batch is the next topic's first
      assert wanted(@current, 2, nil, nil, syllabi, %{}) == [
               {:cards, "a", 0, 0},
               {:cards, "a", 1, 0}
             ]

      # the step's last card has no batch after it
      assert wanted(@current, 9, nil, nil, syllabi, %{}) == [{:cards, "a", 2, 0}]
    end

    test "then the next step's syllabus and its first batch" do
      syllabi = %{"a" => ai(syllabus())}

      assert wanted(@current, 0, @next, 0, syllabi, %{}) == [
               {:cards, "a", 0, 0},
               {:cards, "a", 1, 0},
               {:syllabus, "b"}
             ]

      syllabi = Map.put(syllabi, "b", ai(syllabus()))

      assert wanted(@current, 0, @next, 0, syllabi, %{}) == [
               {:cards, "a", 0, 0},
               {:cards, "a", 1, 0},
               {:cards, "b", 0, 0}
             ]

      # the next step's batch follows the minutes logged on it: 100 minutes
      # are 5 sessions of [2, 2, 1], so session 3 is topic 1's second card
      cards = %{{"a", "0.0"} => ai(batch(0, 3)), {"a", "1.0"} => ai(batch(0, 3))}
      assert wanted(@current, 0, @next, 3, syllabi, cards) == [{:cards, "b", 1, 0}]
    end

    test "nothing for a fallback syllabus's cards" do
      fallback = %Result{
        status: :fallback,
        value: Fallback.syllabus(@current, 10),
        reason: :overloaded
      }

      assert wanted(@current, 4, nil, nil, %{"a" => fallback}, %{}) == []

      # a stored list that failed to refresh is still the coach's: its cards are wanted
      cached = %Result{status: :cached, value: syllabus(), reason: :timeout}
      assert wanted(@current, 9, nil, nil, %{"a" => cached}, %{}) == [{:cards, "a", 2, 0}]
    end

    test "nothing already stored or loading" do
      # the syllabus and the current batch stored on the step, the next batch on its way
      step =
        stored(@current, %{
          "syllabus" => StepSyllabus.to_map(syllabus()),
          "cards" => %{"1.0" => TopicCards.to_map(batch(0, 3))}
        })

      assert wanted(step, 4, nil, nil, %{}, %{{"a", "1.1"} => :loading}) == []

      # a syllabus being asked for: nothing more for that step until it lands
      assert wanted(@current, 4, @next, 0, %{"a" => :loading, "b" => :loading}, %{}) == []

      # a batch that came back is known, whatever it holds
      cards = %{
        {"a", "1.0"} => ai(batch(0, 3)),
        {"a", "1.1"} => %Result{status: :fallback, value: batch(0, 2), reason: :timeout}
      }

      assert wanted(@current, 4, nil, nil, %{"a" => ai(syllabus())}, cards) == []
    end
  end

  describe "view/6" do
    test "view picks the card for the logged minutes" do
      syllabi = %{"a" => ai(syllabus())}
      cards = %{{"a", "1.0"} => ai(batch(3, 3))}

      view = SessionCards.view(@current, at(@current, 4), @minutes, syllabi, cards, %{})

      assert %{slot: %{topic: 1, card: 1, batch: 0, in_batch: 1, topic_sessions: 5}} = view
      assert view.topic_title == "Pattern matching"
      assert view.topic_count == 3
      assert view.card.idea == "Idea 4."
      assert view.result == cards[{"a", "1.0"}]
      assert view.picked == nil
      assert view.tally == %{right: 0, answered: 0}

      # one more session logged: the next card of the same batch
      assert SessionCards.view(@current, at(@current, 5), @minutes, syllabi, cards, %{}).card.idea ==
               "Idea 5."

      # the cards on their way: the topic is known, the card isn't yet
      loading = SessionCards.view(@current, at(@current, 6), @minutes, syllabi, cards, %{})
      assert %{slot: %{topic: 1, card: 3, batch: 1}, card: nil, result: nil} = loading
      assert loading.topic_title == "Pattern matching"

      # no topic list yet
      assert SessionCards.view(@current, 200, @minutes, %{"a" => :loading}, %{}, %{}) == :loading
      assert SessionCards.view(@current, 200, @minutes, %{}, %{}, %{}) == :loading
    end

    test "view reads what's stored on the step, and the answers so far" do
      # topic 1's first card answered right before, its second picked here
      step =
        stored(@current, %{
          "syllabus" => StepSyllabus.to_map(syllabus()),
          "cards" => %{"1.0" => TopicCards.to_map(batch(3, 3))},
          "answers" => %{"1.0" => 1}
        })

      view = SessionCards.view(step, at(step, 4), @minutes, %{}, %{}, %{{"a", 1, 1} => 0})

      assert view.card.idea == "Idea 4."
      assert view.result.status == :cached
      assert view.picked == 0
      assert view.tally == %{right: 1, answered: 2}

      # a stored answer is the one that stands
      stood = put_in(step.coach["answers"]["1.1"], 2)

      assert SessionCards.view(stood, at(step, 4), @minutes, %{}, %{}, %{{"a", 1, 1} => 0}).picked ==
               2
    end

    test "view uses fallback cards under a fallback syllabus" do
      fallback = %Result{
        status: :fallback,
        value: Fallback.syllabus(@current, 10),
        reason: :overloaded
      }

      view = SessionCards.view(@current, at(@current, 0), @minutes, %{"a" => fallback}, %{}, %{})

      assert view.result == fallback
      assert view.topic_title == "Getting started"
      assert view.topic_count == 5
      assert view.card.check == nil
      assert view.card.task =~ "getting started"
      assert view.card.kind == :try
    end

    test "view shows the standard session when a stored batch lacks the card" do
      # stored for a shorter session length: two cards where three are dealt now
      cards = %{{"a", "1.0"} => ai(batch(3, 2))}

      view =
        SessionCards.view(
          @current,
          at(@current, 5),
          @minutes,
          %{"a" => ai(syllabus())},
          cards,
          %{}
        )

      assert view.slot.in_batch == 2
      assert view.card.check == nil
      assert view.card.task =~ "pattern matching"
      # the badge says why
      assert %Result{status: :fallback, reason: :unavailable} = view.result

      # stored like that (before batches were placed), it isn't asked for again
      step =
        stored(@current, %{
          "syllabus" => StepSyllabus.to_map(syllabus()),
          "cards" => %{"1.0" => TopicCards.to_map(batch(3, 2))}
        })

      view = SessionCards.view(step, at(step, 5), @minutes, %{}, %{}, %{})
      assert view.card.check == nil
      assert %Result{status: :fallback, reason: :unavailable} = view.result
      assert wanted(step, 5, nil, nil, %{}, %{}) == [{:cards, "a", 1, 1}]
    end
  end

  # Topic 1 ("Pattern matching") has 5 sessions now, cut [3, 2]. The batches
  # stored below were dealt when it had 7, cut [4, 3]: "1.1" holds cards 4 to 6.
  describe "a batch dealt for another cut" do
    setup do
      step =
        stored(@current, %{
          "syllabus" => StepSyllabus.to_map(syllabus()),
          "cards" => %{
            "1.1" => TopicCards.to_map(placed(batch(4, 3), 4, "Pattern matching"))
          },
          "answers" => %{"1.3" => 1, "1.4" => 1}
        })

      %{step: step}
    end

    test "a card is read by its place in the topic", %{step: step} do
      # session 7 is topic 1's card 4, batch 1's second now: the stored batch's first
      view = SessionCards.view(step, at(step, 7), @minutes, %{}, %{}, %{})

      assert %{slot: %{card: 4, batch: 1, in_batch: 1}} = view
      assert view.card.idea == "Idea 4."
      assert view.result.status == :cached
      assert view.picked == 1
      assert view.tally == %{right: 1, answered: 1}

      # so it isn't asked for again; the next topic's first batch is
      assert wanted(step, 7, nil, nil, %{}, %{}) == [{:cards, "a", 2, 0}]
    end

    test "a stored batch that doesn't hold the card is asked for again", %{step: step} do
      # session 6 is card 3, which the batch never dealt: nothing shows until it
      # comes, and the answer stored for the old card 3 doesn't show
      view = SessionCards.view(step, at(step, 6), @minutes, %{}, %{}, %{})

      assert %{slot: %{card: 3, batch: 1, in_batch: 0}, card: nil, result: nil} = view
      assert view.picked == nil
      assert wanted(step, 6, nil, nil, %{}, %{}) == [{:cards, "a", 1, 1}, {:cards, "a", 2, 0}]

      # it comes, dealt for this cut
      cards = %{{"a", "1.1"} => ai(placed(batch(13, 2), 3, "Pattern matching"))}
      view = SessionCards.view(step, at(step, 6), @minutes, %{}, cards, %{})
      assert view.card.idea == "Idea 13."
      assert wanted(step, 6, nil, nil, %{}, cards) == [{:cards, "a", 2, 0}]
    end

    test "a stored batch dealt for another topic is asked for again", %{step: step} do
      # the topic list changed under it: "1.1" was dealt for another topic
      step =
        put_in(
          step.coach["cards"]["1.1"],
          TopicCards.to_map(placed(batch(3, 2), 3, "Basics"))
        )

      view = SessionCards.view(step, at(step, 6), @minutes, %{}, %{}, %{})

      assert %{card: nil, result: nil, picked: nil} = view
      assert view.tally == %{right: 0, answered: 0}
      assert wanted(step, 6, nil, nil, %{}, %{}) == [{:cards, "a", 1, 1}, {:cards, "a", 2, 0}]
    end

    test "a batch this page asked for that doesn't hold the card is the standard one", %{
      step: step
    } do
      # asked for here before the cut moved: it isn't asked for again
      cards = %{
        {"a", "1.1"} => %Result{
          status: :ai,
          value: placed(batch(4, 3), 4, "Pattern matching"),
          model: "m"
        }
      }

      view = SessionCards.view(step, at(step, 6), @minutes, %{}, cards, %{})

      assert view.card.check == nil
      assert view.card.task =~ "pattern matching"
      assert %Result{status: :fallback, reason: :unavailable} = view.result
      assert view.picked == nil
      assert wanted(step, 6, nil, nil, %{}, cards) == [{:cards, "a", 2, 0}]

      # a failed call keeps its own reason
      failed = %{
        {"a", "1.1"} => %Result{
          status: :cached,
          value: placed(batch(4, 3), 4, "Pattern matching"),
          reason: :timeout
        }
      }

      assert %Result{status: :fallback, reason: :timeout} =
               SessionCards.view(step, at(step, 6), @minutes, %{}, failed, %{}).result
    end
  end

  describe "pick/3" do
    setup do
      cards = %{{"a", "1.0"} => ai(batch(3, 3))}

      view =
        SessionCards.view(
          @current,
          at(@current, 4),
          @minutes,
          %{"a" => ai(syllabus())},
          cards,
          %{}
        )

      %{view: view}
    end

    defp params(changes \\ %{}),
      do: Map.merge(%{"step" => "a", "topic" => "1", "card" => "1", "index" => "2"}, changes)

    test "acts only on the current card of the current step", %{view: view} do
      assert SessionCards.pick(view, "a", params()) == {:ok, 1, 1, 2}

      for bad <- [
            %{"step" => "b"},
            %{"card" => "0"},
            %{"topic" => "0"},
            %{"index" => "-1"},
            %{"index" => "1.5"},
            %{"index" => " 1"},
            %{"index" => 1},
            %{"card" => "x"}
          ] do
        assert SessionCards.pick(view, "a", params(bad)) == :ignore, inspect(bad)
      end

      assert SessionCards.pick(view, "a", Map.delete(params(), "index")) == :ignore
      assert SessionCards.pick(:loading, "a", params()) == :ignore
    end

    test "a card already answered, or one with no check, takes no pick", %{view: view} do
      assert SessionCards.pick(%{view | picked: 0}, "a", params()) == :ignore

      assert SessionCards.pick(%{view | card: %{view.card | check: nil}}, "a", params()) ==
               :ignore
    end
  end
end
