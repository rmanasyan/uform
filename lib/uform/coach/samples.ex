defmodule Uform.Coach.Samples do
  @moduledoc """
  The sample requests `mix uform.llm.record` sends to the model and the live
  smoke test replays: Alex's goal text and Alex's planned `liveview` step. Pure:
  the plan comes from `Uform.Demo.plan/1`, read-only. A skill map is drafted
  for a field outside software, underwater photography.

  To record a new kind, add its sample to `all/1`.
  """

  alias Uform.Coach.{Readiness, Requests, StepSyllabus}
  alias Uform.Demo
  alias Uform.Demo.Personas
  alias Uform.LLM.{Fake, Request, Response}
  alias Uform.Paths.PathStep
  alias Uform.Planning.{Step, Syllabus}
  alias Uform.Skills.{Catalog, Graph}

  @goal_text "I'm a React developer moving to backend work in Elixir and Phoenix, building realtime APIs."

  # What the demo's replan stored: Docker dropped, a day sooner.
  @replan_diff %{
    "added" => [],
    "removed" => [%{"key" => "docker", "to" => 3}],
    "moved" => [],
    "delta_minutes" => -270,
    "delta_finish_days" => -3,
    "budget_changed" => false
  }

  # What the check asked Alex about `liveview`, and rough answers to it.
  @readiness %Readiness{
    questions: [
      %Readiness.Question{
        prompt: "Where does a LiveView keep its state, and what happens when the page reloads?",
        look_for: "State lives in the server process as assigns; a reload starts a new process."
      },
      %Readiness.Question{
        prompt: "How does a click in the browser reach your code and update the page?",
        look_for:
          "A phx-click event reaches handle_event over the websocket and only a diff returns."
      },
      %Readiness.Question{
        prompt: "When would you use a stream instead of a plain list in assigns?",
        look_for: "For large or growing collections, so the server doesn't hold every item."
      }
    ]
  }

  @answers [
    "In the process as assigns. A reload mounts a new process, so the state starts fresh.",
    "The click is sent over the websocket to handle_event, which changes assigns and the page patches.",
    "When the list is long, so it isn't kept in memory."
  ]

  # A field outside software, for a drafted skill map.
  @topic "underwater photography"

  @doc "One request per kind that has a builder, each with `user_id: nil`."
  @spec all(Date.t()) :: [Request.t()]
  def all(today \\ ~D[2026-12-07]) do
    catalog = Catalog.dev()
    graph = Graph.new(catalog)
    alex = Personas.alex()
    {:ok, template} = Catalog.goal_template(catalog, alex.goal_template)
    {:ok, outcome} = Demo.plan(today)
    step = Enum.find(outcome.plan.steps, &(&1.key == "liveview"))

    names = Map.new(graph.skills, fn {key, skill} -> {key, skill.name} end)
    levels = alex.levels |> Enum.filter(fn {_key, level} -> level > 0 end) |> Map.new()
    context = %{goal_title: template.title, session_minutes: alex.availability.session_minutes}

    syllabus_context = %{
      goal_title: template.title,
      total_sessions: Syllabus.total_sessions(step.minutes, alex.availability.session_minutes),
      session_minutes: alex.availability.session_minutes,
      already_said: []
    }

    [
      Requests.interpret_goal(@goal_text, graph),
      Requests.transfer_notes(path_step(step), names, levels, context),
      Requests.step_syllabus(path_step(step), names, levels, syllabus_context),
      Requests.topic_cards(path_step(step), cards_context(syllabus_context)),
      Requests.explain_replan(@replan_diff, names, %{goal_title: template.title, version: 2}),
      Requests.readiness_questions(path_step(step), names, levels),
      Requests.readiness_grade(path_step(step), @readiness, @answers),
      Requests.draft_domain_pack(@topic)
    ]
  end

  @doc """
  What a fixture keeps of an API body: `model`, `stop_reason`, the `text`
  blocks (type and text) and the token counts. Ids, thinking blocks with their
  signatures, fallback markers and every other key are dropped.
  """
  @spec sanitize(map()) :: map()
  def sanitize(%{} = body) do
    usage = Map.get(body, "usage") || %{}

    %{
      "model" => body["model"],
      "stop_reason" => body["stop_reason"],
      "content" =>
        body
        |> Map.get("content", [])
        |> List.wrap()
        |> Enum.filter(&(is_map(&1) and &1["type"] == "text"))
        |> Enum.map(&Map.take(&1, ["type", "text"])),
      "usage" => Map.take(usage, ["input_tokens", "output_tokens"])
    }
  end

  # Topic 0, batch 0 of the hand-written syllabus fixture, sized to the step.
  # sobelow_skip ["Traversal.FileModule"]
  # The path is a fixed fixture, never user input.
  defp cards_context(%{total_sessions: total, session_minutes: minutes}) do
    {:ok, response} =
      :step_syllabus
      |> Fake.fixture_path()
      |> File.read!()
      |> Jason.decode!()
      |> Response.from_api()

    {:ok, syllabus} = StepSyllabus.parse(response.json, ["reactjs"])
    topics = Syllabus.normalize(syllabus.topics, total)
    [first | _] = topics

    %{
      titles: Enum.map(topics, & &1.title),
      topic: 0,
      goal: first.goal,
      carry: carry_note(first.carry),
      kinds: Syllabus.kinds(first.sessions, 0),
      first_card: 0,
      topic_sessions: first.sessions,
      session_minutes: minutes,
      earlier_tasks: []
    }
  end

  defp carry_note(%{from: "none"}), do: nil
  defp carry_note(%{note: note}), do: note

  defp path_step(%Step{} = step) do
    step |> PathStep.changeset() |> Ecto.Changeset.apply_changes()
  end
end
