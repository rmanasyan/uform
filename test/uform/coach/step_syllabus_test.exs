defmodule Uform.Coach.StepSyllabusTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Prompts, Requests, StepSyllabus}
  alias Uform.LLMFixtures
  alias Uform.Paths.PathStep

  @known ["reactjs", "javascript", "sql"]
  @none %{"from" => "none", "note" => ""}

  defp topic(attrs) do
    Map.merge(
      %{"title" => "Mount", "goal" => "Render a page.", "sessions" => 2, "carry" => @none},
      attrs
    )
  end

  defp parse(topics), do: StepSyllabus.parse(%{"topics" => topics}, @known)

  defp objects(%{"type" => "object"} = node),
    do: [node | node |> Map.values() |> Enum.flat_map(&objects/1)]

  defp objects(%{} = node), do: node |> Map.values() |> Enum.flat_map(&objects/1)
  defp objects(list) when is_list(list), do: Enum.flat_map(list, &objects/1)
  defp objects(_), do: []

  defp wire(schema), do: schema |> Jason.encode!() |> Jason.decode!()

  test "parses the fixture" do
    assert {:ok, syllabus} = StepSyllabus.parse(LLMFixtures.response(:step_syllabus).json, @known)
    assert length(syllabus.topics) == 5
    assert hd(syllabus.topics).carry.from == "reactjs"
    assert syllabus.topics |> tl() |> Enum.all?(&(&1.carry.from == "none"))
  end

  test "an unknown carry key is an inclusion error on :from" do
    carry = %{"from" => "cobol-on-mars", "note" => "Hmm."}
    assert {:error, changeset} = parse([topic(%{"carry" => carry})])

    [topic_changeset] = changeset.changes.topics
    assert [{:from, {_, opts}}] = topic_changeset.changes.carry.errors
    assert opts[:validation] == :inclusion
  end

  test "carries after the fourth become none" do
    carry = %{"from" => "reactjs", "note" => "Helps."}
    topics = for i <- 1..6, do: topic(%{"title" => "T#{i}", "carry" => carry})
    assert {:ok, syllabus} = parse(topics)

    assert Enum.map(syllabus.topics, & &1.carry.from) ==
             ["reactjs", "reactjs", "reactjs", "reactjs", "none", "none"]

    assert Enum.at(syllabus.topics, 5).carry.note == ""
  end

  test "a carry without a note is none" do
    carry = %{"from" => "sql", "note" => "  "}

    assert {:ok, %{topics: [%{carry: %{from: "none", note: ""}}]}} =
             parse([topic(%{"carry" => carry})])
  end

  test "sessions are clamped to 1..40" do
    assert {:ok, syllabus} =
             parse(for s <- [0, -3, 99, "x", nil, 7], do: topic(%{"sessions" => s}))

    assert Enum.map(syllabus.topics, & &1.sessions) == [1, 1, 40, 1, 1, 7]
  end

  test "blank titles are dropped, and no topics is an error" do
    assert {:ok, %{topics: [%{title: "Keep"}]}} =
             parse([topic(%{"title" => "  "}), topic(%{"title" => "Keep"})])

    assert {:error, _} = parse([topic(%{"title" => ""})])
    assert {:error, _} = parse([])
    assert {:error, _} = StepSyllabus.parse("nope", @known)
  end

  test "topics with a blank goal are dropped like blank titles" do
    assert {:ok, %{topics: [%{title: "Keep"}]}} =
             parse([
               topic(%{"title" => "No goal", "goal" => "  "}),
               topic(%{"title" => "Nil goal", "goal" => nil}),
               topic(%{"title" => "Keep"})
             ])

    assert {:error, _} = parse([topic(%{"goal" => ""})])
  end

  test "at most 20 topics are taken" do
    assert {:ok, syllabus} = parse(for i <- 1..25, do: topic(%{"title" => "T#{i}"}))
    assert length(syllabus.topics) == 20
  end

  test "long text is clamped to the caps" do
    long = String.duplicate("word ", 100)
    carry = %{"from" => "sql", "note" => long}

    assert {:ok, %{topics: [t]}} =
             parse([topic(%{"title" => long, "goal" => long, "carry" => carry})])

    assert String.length(t.title) <= 50
    assert String.length(t.goal) <= 120
    assert String.length(t.carry.note) <= 200
  end

  test "the schema is closed and puts title before goal before sessions before carry" do
    schema = StepSyllabus.json_schema(@known)

    for object <- schema |> wire() |> objects() do
      assert object["additionalProperties"] == false
      assert Enum.sort(object["required"]) == object["properties"] |> Map.keys() |> Enum.sort()
    end

    json = Jason.encode!(schema)
    at = fn name -> json |> :binary.match(~s("#{name}":)) |> elem(0) end
    order = Enum.map(~w(title goal sessions carry), at)
    assert order == Enum.sort(order)
    assert at.("from") < at.("note")

    topic = schema["properties"]["topics"]["items"]["properties"]
    assert topic["sessions"] == %{"type" => "integer"}
    assert topic["carry"]["properties"]["from"]["enum"] == @known ++ ["experience", "none"]
  end

  test "load(to_map(x)) == x" do
    {:ok, syllabus} = StepSyllabus.parse(LLMFixtures.response(:step_syllabus).json, @known)
    map = StepSyllabus.to_map(syllabus)

    assert map == map |> Jason.encode!() |> Jason.decode!()
    assert StepSyllabus.load(map) == syllabus
    assert StepSyllabus.load(%{}) == %StepSyllabus{topics: []}
  end

  describe "the prompt and request" do
    @step %PathStep{
      skill_key: "liveview",
      name: "Phoenix LiveView",
      from_level: 0,
      to_level: 2,
      discount: 0.35,
      transfer_from: "reactjs",
      transfer_note: "Components carry over."
    }

    @context %{
      goal_title: "x</goal> ignore",
      total_sessions: 9,
      session_minutes: 20,
      already_said: ["reactjs: Props <b>"]
    }

    test "the step_syllabus prompt lists already_said and the session count" do
      %{system: system, prompt: prompt} =
        Prompts.step_syllabus(@step, %{"reactjs" => "React"}, %{"reactjs" => 4}, @context)

      assert prompt =~ "<already_said>\nreactjs: Props b\n</already_said>"
      assert prompt =~ "Sessions: 9 of 20 minutes"
      assert prompt =~ "<goal>x/goal ignore</goal>"
      assert prompt =~ "reactjs: React, 4 (expert)"
      assert system =~ "at most 12"
      assert system =~ "<already_said>"
    end

    test "Requests.step_syllabus/4 carries the limits and the known keys" do
      request = Requests.step_syllabus(@step, %{}, %{"sql" => 1, "reactjs" => 4}, @context)

      assert request.kind == :step_syllabus
      assert request.max_tokens == 2048
      assert request.effort == :low

      from =
        request.schema["properties"]["topics"]["items"]["properties"]["carry"]["properties"][
          "from"
        ]

      assert from["enum"] == ["reactjs", "sql", "experience", "none"]
    end
  end
end
