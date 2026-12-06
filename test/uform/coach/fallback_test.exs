defmodule Uform.Coach.FallbackTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Fallback, GoalInterpretation}
  alias Uform.Coach.TransferNotes.CarriesOver
  alias Uform.Paths.PathStep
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
end
