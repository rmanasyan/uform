defmodule Uform.Coach.GoalInterpretationTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{GoalInterpretation, Requests}
  alias Uform.LLMFixtures
  alias Uform.Planning.Target
  alias Uform.Skills.{Catalog, Graph}

  @graph Graph.new(Catalog.dev())

  defp skill(key, attrs \\ %{}) do
    Map.merge(
      %{"key" => key, "target_level" => 2, "importance" => "core", "why" => "because"},
      attrs
    )
  end

  defp json(attrs \\ %{}) do
    Map.merge(
      %{
        "kind" => "role",
        "title" => "A goal",
        "skills" => [skill("elixir")],
        "unknown_terms" => []
      },
      attrs
    )
  end

  defp objects(%{"type" => "object"} = node),
    do: [node | node |> Map.values() |> Enum.flat_map(&objects/1)]

  defp objects(%{} = node), do: node |> Map.values() |> Enum.flat_map(&objects/1)
  defp objects(list) when is_list(list), do: Enum.flat_map(list, &objects/1)
  defp objects(_), do: []

  # The schema as it goes over the wire: properties are ordered objects there.
  defp wire(schema), do: schema |> Jason.encode!() |> Jason.decode!()

  test "every object in the schema is closed and requires all its properties" do
    schema = GoalInterpretation.json_schema(@graph)
    objects = schema |> wire() |> objects()
    assert length(objects) == 2

    for object <- objects do
      assert object["additionalProperties"] == false
      assert Enum.sort(object["required"]) == object["properties"] |> Map.keys() |> Enum.sort()
    end
  end

  # The model fills properties in the order it gets them: it names the goal
  # before its skills, and each skill before rating its level and importance.
  test "the schema asks for the title before the skills, and each skill's key first" do
    json = Jason.encode!(GoalInterpretation.json_schema(@graph))
    at = fn name -> json |> :binary.match(~s("#{name}":)) |> elem(0) end

    assert at.("kind") < at.("title")
    assert at.("title") < at.("skills")
    assert at.("skills") < at.("unknown_terms")
    assert at.("key") < at.("target_level")
    assert at.("target_level") < at.("importance")
    assert at.("importance") < at.("why")
  end

  test "the key enum is the graph's keys, sorted" do
    schema = GoalInterpretation.json_schema(@graph)
    key = schema["properties"]["skills"]["items"]["properties"]["key"]

    assert key["enum"] == @graph.skills |> Map.keys() |> Enum.sort()

    assert schema["properties"]["skills"]["items"]["properties"]["target_level"] ==
             %{"type" => "integer", "enum" => [1, 2, 3, 4]}
  end

  test "the fixture parses" do
    assert {:ok, gi} =
             GoalInterpretation.parse(LLMFixtures.response(:interpret_goal).json, @graph)

    assert gi.kind == :role
    assert gi.title == "Elixir backend developer"
    assert gi.unknown_terms == ["realtime APIs"]
    assert Enum.map(gi.skills, & &1.key) == ~w(elixir phoenix ecto postgresql otp liveview)
  end

  test "a key outside the graph is rejected" do
    assert {:error, cs} =
             GoalInterpretation.parse(json(%{"skills" => [skill("cobol-on-mars")]}), @graph)

    assert %{skills: _} = Uform.DataCase.errors_on(cs)
  end

  test "no skills, a level outside 1..4, an unknown kind and a blank title are rejected" do
    assert {:error, _} = GoalInterpretation.parse(json(%{"skills" => []}), @graph)

    assert {:error, _} =
             GoalInterpretation.parse(
               json(%{"skills" => [skill("elixir", %{"target_level" => 5})]}),
               @graph
             )

    assert {:error, _} =
             GoalInterpretation.parse(
               json(%{"skills" => [skill("elixir", %{"target_level" => 0})]}),
               @graph
             )

    assert {:error, _} = GoalInterpretation.parse(json(%{"kind" => "hobby"}), @graph)
    assert {:error, _} = GoalInterpretation.parse(json(%{"title" => "   "}), @graph)
  end

  test "20 distinct skills keep 15" do
    keys = @graph.skills |> Map.keys() |> Enum.sort() |> Enum.take(20)

    assert {:ok, gi} =
             GoalInterpretation.parse(json(%{"skills" => Enum.map(keys, &skill/1)}), @graph)

    assert Enum.map(gi.skills, & &1.key) == Enum.take(keys, 15)
  end

  test "a long title and why are cut, strings trimmed" do
    long = String.duplicate("x", 300)

    assert {:ok, gi} =
             GoalInterpretation.parse(
               json(%{"title" => "  " <> long, "skills" => [skill("elixir", %{"why" => long})]}),
               @graph
             )

    assert String.length(gi.title) == 120
    assert [%{why: why}] = gi.skills
    assert String.length(why) == 200
  end

  test "a duplicate key keeps the first" do
    skills = [skill("elixir", %{"target_level" => 3}), skill("elixir", %{"target_level" => 1})]

    assert {:ok, %{skills: [%{key: "elixir", target_level: 3}]}} =
             GoalInterpretation.parse(json(%{"skills" => skills}), @graph)
  end

  test "unknown terms keep at most 5 of up to 60 characters" do
    terms = ["  a  ", "", String.duplicate("t", 90), "b", "c", "d", "e", "f"]
    assert {:ok, gi} = GoalInterpretation.parse(json(%{"unknown_terms" => terms}), @graph)
    assert length(gi.unknown_terms) == 5
    assert Enum.at(gi.unknown_terms, 0) == "a"
    assert String.length(Enum.at(gi.unknown_terms, 1)) == 60
  end

  test "to_targets/2 builds targets with the given origin" do
    {:ok, gi} = GoalInterpretation.parse(json(), @graph)

    assert [%Target{key: "elixir", level: 2, importance: :core, origin: :keywords}] =
             GoalInterpretation.to_targets(gi, :keywords)
  end

  describe "matches_template?/2" do
    setup do
      {:ok, template} = Catalog.goal_template(Catalog.dev(), "devops-engineer")

      skills =
        Enum.map(template.targets, fn t ->
          skill(t.key, %{"target_level" => t.level, "importance" => Atom.to_string(t.importance)})
        end)

      {:ok, gi} =
        GoalInterpretation.parse(json(%{"title" => template.title, "skills" => skills}), @graph)

      %{template: template, gi: gi}
    end

    test "is true for the template's title (any case) and its skills, levels and importance", %{
      template: template,
      gi: gi
    } do
      assert GoalInterpretation.matches_template?(gi, template)
      assert GoalInterpretation.matches_template?(%{gi | title: " devops engineer "}, template)

      assert GoalInterpretation.matches_template?(
               %{gi | skills: Enum.reverse(gi.skills)},
               template
             )
    end

    test "is false for another title, level or importance, or a skill more or less", %{
      template: template,
      gi: gi
    } do
      [first | rest] = gi.skills
      extra = %{first | key: "elixir"}

      refute GoalInterpretation.matches_template?(%{gi | title: "Platform Engineer"}, template)

      refute GoalInterpretation.matches_template?(
               %{gi | skills: [%{first | target_level: 4} | rest]},
               template
             )

      # importance orders the plan and decides what a tight budget drops
      refute GoalInterpretation.matches_template?(
               %{gi | skills: [%{first | importance: :recommended} | rest]},
               template
             )

      refute GoalInterpretation.matches_template?(%{gi | skills: rest}, template)
      refute GoalInterpretation.matches_template?(%{gi | skills: [extra | gi.skills]}, template)
    end
  end

  describe "a blank title with the goal text" do
    test "becomes the goal text" do
      assert {:ok, gi} =
               GoalInterpretation.parse(json(%{"title" => "  "}), @graph, "  Learn Elixir  ")

      assert gi.title == "Learn Elixir"
    end

    test "is clamped to the title limit" do
      long = String.duplicate("word ", 60)
      assert {:ok, gi} = GoalInterpretation.parse(json(%{"title" => ""}), @graph, long)
      assert String.length(gi.title) <= 120
    end

    test "a real title is kept" do
      assert {:ok, gi} = GoalInterpretation.parse(json(%{"title" => "Mine"}), @graph, "other")
      assert gi.title == "Mine"
    end

    test "the request's parse supplies the goal text" do
      request = Requests.interpret_goal("Learn Elixir", @graph)
      assert {:ok, gi} = request.parse.(json(%{"title" => ""}))
      assert gi.title == "Learn Elixir"
    end
  end
end
