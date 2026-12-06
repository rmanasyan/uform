defmodule Uform.Coach.FallbackTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Fallback, GoalInterpretation}
  alias Uform.Skills.{Catalog, Graph}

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

  test "a long text is cut to 80 characters at a word boundary" do
    text = "Learn Docker " <> String.duplicate("and then some more words ", 8)
    assert {:ok, gi} = match(text)
    assert String.length(gi.title) <= 80
    assert String.starts_with?(text, gi.title)
    refute String.ends_with?(gi.title, " ")
  end

  test "words that match nothing are :no_match" do
    assert match("asdf qwerty") == :no_match
  end
end
