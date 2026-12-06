defmodule Uform.Coach.FallbackTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Coach.{Fallback, GoalInterpretation, TopicCards}
  alias Uform.Coach.TransferNotes.CarriesOver
  alias Uform.Paths.PathStep
  alias Uform.Planning.Syllabus
  alias Uform.Skills.{Affinity, Catalog, Graph, Skill}

  @catalog Catalog.dev()
  @graph Graph.new(@catalog)
  @templates @catalog.goal_templates

  defp match(text), do: Fallback.interpret_goal(text, @graph, @templates)

  defp levels(%GoalInterpretation{skills: skills}),
    do: Map.new(skills, &{&1.key, &1.target_level})

  test "an Elixir backend developer matches its template" do
    assert {:ok, gi} = match("I want to become an Elixir backend developer")
    template = Enum.find(@templates, &(&1.key == "elixir-backend-developer"))
    assert gi.kind == :role
    assert gi.title == template.title
    assert gi.unknown_terms == []

    assert Enum.sort(Map.keys(levels(gi))) ==
             template.targets |> Enum.map(& &1.key) |> Enum.sort()

    assert Enum.all?(
             gi.skills,
             &(&1.why == "Part of #{template.title}" or &1.why == "Named in your goal")
           )
  end

  test "a realtime web app matches that template and adds the skills it names" do
    assert {:ok, gi} = match("Build a realtime web app with Phoenix and Docker")
    assert gi.kind == :project
    assert gi.title == "Build a realtime web app"
    assert levels(gi)["phoenix"] == 3
    assert levels(gi)["docker"] == 2
    assert Enum.find(gi.skills, &(&1.key == "docker")).why == "Named in your goal"
  end

  test "without a template, matched skills come in at level 2" do
    assert {:ok, gi} = match("Learn Docker and Kubernetes for work")
    assert gi.kind == :project
    assert levels(gi) == %{"docker" => 2, "kubernetes" => 2}
    assert Enum.all?(gi.skills, &(&1.importance == :core))
    assert gi.title == "Learn Docker and Kubernetes for work"
  end

  # Cut by Text.clamp/2, so the cut says so with an ellipsis.
  test "a long text is cut to 80 characters at a word boundary" do
    text = "Learn Docker " <> String.duplicate("and then some more words ", 8)
    assert {:ok, gi} = match(text)
    assert String.length(gi.title) <= 80
    assert String.ends_with?(gi.title, "…")
    kept = String.trim_trailing(gi.title, "…")
    assert String.starts_with?(text, kept <> " ")
    refute String.ends_with?(kept, " ")
  end

  test "words that match nothing are :no_match" do
    assert match("asdf qwerty") == :no_match
  end

  describe "transfer_notes/3" do
    # Five skills transfer into "target"; the learner knows all but "e".
    defp notes_graph do
      skills = for key <- ~w(a b c d e target), do: %Skill{key: key, name: String.upcase(key)}

      affinities =
        for {from, factor} <- [a: 0.1, b: 0.4, c: 0.3, d: 0.2, e: 0.6] do
          %Affinity{from: "#{from}", to: "target", factor: factor, note: "From #{from}."}
        end

      Graph.from_parts(skills, [], affinities)
    end

    defp target_step(transfer_note \\ nil),
      do: %PathStep{skill_key: "target", name: "Target", transfer_note: transfer_note}

    @known %{"a" => 1, "b" => 2, "c" => 3, "d" => 1, "e" => 0}

    test "carries over at most 3 known sources, strongest first" do
      notes = Fallback.transfer_notes(target_step(), notes_graph(), @known)

      assert notes.carries_over == [
               %CarriesOver{from: "b", note: "From b."},
               %CarriesOver{from: "c", note: "From c."},
               %CarriesOver{from: "d", note: "From d."}
             ]
    end

    test "leaves out a source the learner hasn't reached level 1 in" do
      notes = Fallback.transfer_notes(target_step(), notes_graph(), @known)
      refute Enum.any?(notes.carries_over, &(&1.from == "e"))

      notes = Fallback.transfer_notes(target_step(), notes_graph(), %{"e" => 1})
      assert [%CarriesOver{from: "e"}] = notes.carries_over
    end

    test "drops the note the step already shows as its own transfer note" do
      notes = Fallback.transfer_notes(target_step(" From b. "), notes_graph(), @known)
      assert Enum.map(notes.carries_over, & &1.from) == ~w(c d a)
    end

    test "keeps the estimate and adds nothing the catalog lacks" do
      notes = Fallback.transfer_notes(target_step(), notes_graph(), %{})

      assert notes.carries_over == []
      assert {notes.differs, notes.pitfalls, notes.doc_links} == {[], [], []}
      assert {notes.adjust.action, notes.adjust.pct} == {:keep, 0}
      assert notes.micro_task =~ "Spend 20 minutes on the official Target"
    end

    test "a skill map's skill gets a micro-task for any field, not software's" do
      graph = Graph.put_skills(@graph, [loaf_skill()], [], [])
      notes = Fallback.transfer_notes(loaf_step(), graph, %{})

      assert notes.micro_task ==
               "Spend 20 minutes practising Shaping a loaf, then note one thing that surprised you."
    end
  end

  # A skill map's row, keyed like every custom skill.
  defp loaf_skill, do: %Skill{key: "u-shaping-a-loaf", name: "Shaping a loaf", origin: :ai}
  defp loaf_step, do: %PathStep{skill_key: "u-shaping-a-loaf", name: "Shaping a loaf"}

  describe "self_check/2" do
    test "a catalog skill's checks send the learner to the official docs" do
      step = %PathStep{skill_key: "elixir", name: "Elixir"}

      assert [_explain, build, _differs] = Fallback.self_check(step, %{})
      assert build == "Build or change something small with Elixir using only the official docs."
    end

    test "a skill map's skill gets checks for any field, not software's" do
      assert Fallback.self_check(loaf_step(), %{}) == [
               "Explain what Shaping a loaf involves, in your own words, without notes.",
               "Try Shaping a loaf once from start to finish without looking anything up.",
               "Name one mistake beginners make with Shaping a loaf, and how you'd avoid it."
             ]
    end
  end

  describe "syllabus/2" do
    setup do
      %{step: %PathStep{skill_key: "target", name: "Target"}}
    end

    defp sessions(step, total), do: Enum.map(Fallback.syllabus(step, total).topics, & &1.sessions)

    test "standard phases fit a small total", %{step: step} do
      syllabus = Fallback.syllabus(step, 2)

      assert Enum.map(syllabus.topics, & &1.title) == ["Getting started", "Core ideas"]
      assert sessions(step, 2) == [1, 1]
    end

    test "five phases named as topics, no carry", %{step: step} do
      syllabus = Fallback.syllabus(step, 12)

      assert Enum.map(syllabus.topics, & &1.title) == [
               "Getting started",
               "Core ideas",
               "Everyday patterns",
               "Project layout and tooling",
               "Errors and debugging"
             ]

      assert hd(syllabus.topics).goal == "Install Target and run a first small example."
      assert Enum.all?(syllabus.topics, &(&1.carry.from == "none" and &1.carry.note == ""))
    end

    test "set-up and review take one session each up to ten", %{step: step} do
      assert sessions(step, 5) == [1, 1, 1, 1, 1]
      assert sessions(step, 6) == [1, 2, 1, 1, 1]
      assert sessions(step, 10) == [1, 3, 3, 2, 1]
    end

    test "past ten they take two, never scaled by weight, and the rest splits 3:3:2", %{
      step: step
    } do
      assert sessions(step, 11) == [2, 3, 2, 2, 2]
      assert sessions(step, 22) == [2, 7, 7, 4, 2]
      assert sessions(step, 84) == [2, 30, 30, 20, 2]
    end

    property "every total is met exactly, each topic at least one session, as fitted", %{
      step: step
    } do
      check all(total <- integer(1..200)) do
        topics = Fallback.syllabus(step, total).topics
        counts = Enum.map(topics, & &1.sessions)

        assert Enum.sum(counts) == total
        assert length(counts) == min(5, total)
        assert Enum.all?(counts, &(&1 >= 1))
        assert hd(counts) <= 2 and List.last(counts) <= 2
        # the fitting Today and the coach apply leaves them as they are
        assert topics |> Syllabus.normalize(total) |> Enum.map(& &1.sessions) == counts
      end
    end
  end

  # A skill from a domain pack (any field, not software): its key is "u-…".
  describe "a domain pack step" do
    setup do
      %{step: %PathStep{skill_key: "u-buoyancy-control", name: "Buoyancy control"}}
    end

    # Words that assume software.
    @software ~r/install|terminal|docs|code|script|function|run it|tool/i

    test "gets neutral phases", %{step: step} do
      syllabus = Fallback.syllabus(step, 12)

      assert Enum.map(syllabus.topics, & &1.title) == [
               "Getting started",
               "Core ideas",
               "Everyday practice",
               "A small project of your own",
               "Review"
             ]

      for topic <- syllabus.topics, [card] = Fallback.cards(step, topic, [:try]).cards do
        refute topic.goal =~ @software, topic.goal
        refute card.idea =~ @software, card.idea
        refute card.idea == topic.goal
        assert card.idea =~ "Buoyancy control"
      end
    end

    test "gets routines with a guide, memory and something of its own", %{step: step} do
      coach_topic = %{title: "Trim at depth", goal: "Hold a level trim at depth."}

      for topic <- [coach_topic | Fallback.syllabus(step, 12).topics] do
        [try, practise, use] = tasks(step, topic)

        assert try =~ "guide you trust"
        assert practise =~ "from memory"
        assert use =~ "something of your own"

        for task <- [try, practise, use], do: refute(task =~ @software, task)
      end

      [try, practise, _use] = tasks(step, coach_topic)
      assert try =~ "a first exercise for trim at depth"
      assert practise =~ "last session for trim at depth"
    end
  end

  describe "cards/3" do
    setup do
      %{step: %PathStep{skill_key: "target", name: "Target"}}
    end

    defp tasks(step, topic),
      do: Fallback.cards(step, topic, [:try, :practise, :use]).cards |> Enum.map(& &1.task)

    test "one check-less card per kind, with no link", %{step: step} do
      topic = %{title: "Core ideas", goal: "Learn the main ideas of Target."}

      assert %TopicCards{cards: cards} = Fallback.cards(step, topic, [:try, :use])

      assert Enum.map(cards, & &1.kind) == [:try, :use]
      assert Enum.all?(cards, &(&1.doc_url == "" and is_nil(&1.check)))
    end

    test "a standard phase's idea is a fact about the skill, not its goal", %{step: step} do
      for topic <- Fallback.syllabus(step, 12).topics do
        [card] = Fallback.cards(step, topic, [:try]).cards

        refute card.idea == topic.goal
        assert card.idea =~ "Target"
      end

      [card] = Fallback.cards(step, %{title: "Core ideas", goal: "Learn them."}, [:try]).cards

      assert card.idea ==
               "A few core ideas carry most of Target, and the rest of this step builds on them."
    end

    test "each kind has its own routine, the topic in lower case and the official docs named",
         %{step: step} do
      [try, practise, use] = tasks(step, %{title: "Core ideas", goal: "Learn them."})

      assert try ==
               "Find the pages on core ideas in the official Target docs and read them with a " <>
                 "terminal open. Type the first example in yourself rather than pasting it, run " <>
                 "it, then change one thing and run it again."

      assert practise =~ "last session on core ideas"
      assert use =~ "what you now know of core ideas"

      for task <- [try, practise, use] do
        refute task =~ "Core ideas"
        refute task =~ "Spend this session"
        refute task =~ "trusted guide"
      end
    end

    test "a coach's topic keeps its goal as the idea and any name it starts with", %{step: step} do
      topic = %{title: "Pattern matching", goal: "Match tuples and maps in function heads."}

      [card] = Fallback.cards(step, topic, [:try]).cards
      assert card.idea == "Match tuples and maps in function heads."
      assert card.task =~ "the pages on pattern matching in"

      [task | _] = tasks(step, %{title: "Real-time updates", goal: "A goal."})
      assert task =~ "the pages on real-time updates in"

      for title <- ["GenServer basics", "SQL joins", "Target releases", "I/O and files"] do
        [task | _] = tasks(step, %{title: title, goal: "A goal."})
        assert task =~ "the pages on #{title} in", title
      end
    end
  end
end
