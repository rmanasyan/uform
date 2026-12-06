defmodule Uform.Planning.SyllabusTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Planning.Syllabus

  describe "total_sessions/2" do
    test "rounds up and never drops below one" do
      assert Syllabus.total_sessions(1782, 20) == 90
      assert Syllabus.total_sessions(10, 20) == 1
      assert Syllabus.total_sessions(0, 20) == 1
    end
  end

  describe "batches/1" do
    test "splits as evenly as possible, larger first" do
      assert Syllabus.batches(7) == [4, 3]
      assert Syllabus.batches(5) == [3, 2]
      assert Syllabus.batches(9) == [3, 3, 3]
      assert Syllabus.batches(4) == [4]
      assert Syllabus.batches(1) == [1]
    end
  end

  describe "locate/2" do
    test "the first session is the first card, a try" do
      assert %{topic: 0, card: 0, batch: 0, in_batch: 0, kind: :try, topic_sessions: 3, total: 8} =
               Syllabus.locate([3, 5], 0)
    end

    test "the last card of a topic is a use" do
      assert Syllabus.locate([3, 5], 2).kind == :use
      assert Syllabus.locate([3, 5], 1).kind == :practise
    end

    test "moves on to the next topic" do
      assert %{topic: 1, card: 0, kind: :try} = Syllabus.locate([3, 5], 3)
    end

    test "finds the batch inside a topic" do
      assert %{topic: 1, card: 4, batch: 1, in_batch: 1, kind: :use} = Syllabus.locate([3, 5], 7)
    end

    test "pins to the last card past the end" do
      assert %{topic: 1, card: 4} = Syllabus.locate([3, 5], 99)
    end

    test "a single-session topic is a try" do
      assert Syllabus.locate([1], 0).kind == :try
    end
  end

  describe "kinds/2" do
    test "gives the kinds of one batch" do
      assert Syllabus.kinds(5, 0) == [:try, :practise, :practise]
      assert Syllabus.kinds(5, 1) == [:practise, :use]
    end
  end

  describe "first_card/2" do
    test "the card a batch starts at, in its topic" do
      assert Syllabus.first_card(5, 0) == 0
      assert Syllabus.first_card(5, 1) == 3
      assert Syllabus.first_card(9, 2) == 6
    end

    test "agrees with locate/2 for every batch" do
      for sessions <- 1..20, batch <- 0..(length(Syllabus.batches(sessions)) - 1) do
        first = Syllabus.first_card(sessions, batch)
        assert %{batch: ^batch, in_batch: 0} = Syllabus.locate([sessions], first)
      end
    end
  end

  describe "next_batch/2" do
    test "next in the topic, then the next topic, then nil" do
      assert Syllabus.next_batch([3, 5], Syllabus.locate([3, 5], 0)) == {1, 0}
      assert Syllabus.next_batch([3, 5], Syllabus.locate([3, 5], 3)) == {1, 1}
      assert Syllabus.next_batch([3, 5], Syllabus.locate([3, 5], 6)) == nil
    end
  end

  describe "batch_key/2" do
    test "joins topic and batch" do
      assert Syllabus.batch_key(2, 1) == "2.1"
    end
  end

  describe "session_no/3" do
    test "counts the sessions already studied" do
      assert Syllabus.session_no(100, 100, 20) == 0
      assert Syllabus.session_no(100, 39, 20) == 3
      assert Syllabus.session_no(100, 150, 20) == 0
    end
  end

  describe "normalize/2" do
    test "empty stays empty" do
      assert Syllabus.normalize([], 5) == []
    end

    test "rescales a single topic to the total, keeping other keys" do
      assert Syllabus.normalize([%{sessions: 1, title: "a"}], 3) == [%{sessions: 3, title: "a"}]
    end

    test "merges the adjacent pair with the smallest weight, leftmost on ties" do
      topics = [%{sessions: 1, t: "a"}, %{sessions: 1, t: "b"}, %{sessions: 1, t: "c"}]
      assert [%{t: "a", sessions: 1}, %{t: "c", sessions: 1}] = Syllabus.normalize(topics, 2)
    end

    test "never pushes the sum over the total" do
      topics = [%{sessions: 1}, %{sessions: 1}, %{sessions: 100}]
      assert Enum.sum(Enum.map(Syllabus.normalize(topics, 3), & &1.sessions)) == 3
    end
  end

  defp weights, do: list_of(integer(1..40), min_length: 1, max_length: 25)

  defp topics(ws), do: ws |> Enum.with_index() |> Enum.map(fn {w, i} -> %{sessions: w, id: i} end)

  describe "properties" do
    property "normalize keeps the sum exact" do
      check all(ws <- weights(), total <- integer(1..400)) do
        result = Syllabus.normalize(topics(ws), total)
        assert Enum.sum(Enum.map(result, & &1.sessions)) == total
      end
    end

    property "every topic keeps at least one session" do
      check all(ws <- weights(), total <- integer(1..400)) do
        assert Enum.all?(Syllabus.normalize(topics(ws), total), &(&1.sessions >= 1))
      end
    end

    property "at most min(12, total) topics" do
      check all(ws <- weights(), total <- integer(1..400)) do
        assert length(Syllabus.normalize(topics(ws), total)) <= min(12, total)
      end
    end

    property "order is kept" do
      check all(ws <- weights(), total <- integer(1..400)) do
        ids = Enum.map(Syllabus.normalize(topics(ws), total), & &1.id)
        assert hd(ids) == 0
        assert ids == Enum.sort(ids)
      end
    end

    property "locate is monotonic in session_no" do
      check all(ws <- weights(), total <- integer(1..400)) do
        sessions = Enum.map(Syllabus.normalize(topics(ws), total), & &1.sessions)

        positions =
          for n <- 0..(total - 1) do
            slot = Syllabus.locate(sessions, n)
            {slot.topic, slot.card}
          end

        assert positions == Enum.sort(positions)
      end
    end

    property "every session maps to one slot inside its topic's batches" do
      check all(ws <- weights(), total <- integer(1..400)) do
        sessions = Enum.map(Syllabus.normalize(topics(ws), total), & &1.sessions)

        for n <- 0..(total - 1) do
          slot = Syllabus.locate(sessions, n)
          size = Enum.at(Syllabus.batches(slot.topic_sessions), slot.batch)
          assert slot.in_batch < size
          assert slot.topic_sessions == Enum.at(sessions, slot.topic)
        end
      end
    end
  end
end
