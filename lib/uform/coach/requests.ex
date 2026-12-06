defmodule Uform.Coach.Requests do
  @moduledoc """
  One `Uform.LLM.Request` builder per coach call: prompt, schema, token limit
  and the parser that validates the answer. Pure.
  """

  alias Uform.Coach.{
    DomainDraft,
    GoalInterpretation,
    Prompts,
    Readiness,
    ReadinessGrade,
    ReplanExplanation,
    StepSyllabus,
    TopicCards,
    TransferNotes
  }

  alias Uform.LLM.Request
  alias Uform.Paths.PathStep
  alias Uform.Skills.Graph

  @doc "The request that reads a free-text goal (2048 tokens, low effort)."
  @spec interpret_goal(String.t(), Graph.t()) :: Request.t()
  def interpret_goal(text, %Graph{} = graph) do
    %{system: system, prompt: prompt} = Prompts.interpret_goal(text, graph)

    %Request{
      kind: :interpret_goal,
      system: system,
      prompt: prompt,
      schema: GoalInterpretation.json_schema(graph),
      max_tokens: 2048,
      effort: :low,
      parse: &GoalInterpretation.parse(&1, graph, text)
    }
  end

  @doc """
  The request that writes the notes for one path step (3000 tokens, low
  effort). `names` maps skill keys to display names, `levels` is what the
  learner knows, and `context` carries the goal title and session length.
  """
  @spec transfer_notes(PathStep.t(), %{String.t() => String.t()}, %{String.t() => 1..4}, %{
          goal_title: String.t(),
          session_minutes: pos_integer()
        }) :: Request.t()
  def transfer_notes(%PathStep{} = step, names, levels, context) do
    %{system: system, prompt: prompt} = Prompts.transfer_notes(step, names, levels, context)
    known = levels |> Map.keys() |> Enum.sort()

    %Request{
      kind: :transfer_notes,
      system: system,
      prompt: prompt,
      schema: TransferNotes.json_schema(known),
      max_tokens: 3000,
      effort: :low,
      parse: &TransferNotes.parse(&1, known)
    }
  end

  @doc """
  The request that writes the topic list for one path step (2048 tokens, low
  effort). `context` carries the goal title, `total_sessions`,
  `session_minutes` and `already_said`, the carry-over lines earlier steps used.
  """
  @spec step_syllabus(PathStep.t(), %{String.t() => String.t()}, %{String.t() => 1..4}, %{
          goal_title: String.t(),
          total_sessions: pos_integer(),
          session_minutes: pos_integer(),
          already_said: [String.t()]
        }) :: Request.t()
  def step_syllabus(%PathStep{} = step, names, levels, context) do
    %{system: system, prompt: prompt} = Prompts.step_syllabus(step, names, levels, context)
    known = levels |> Map.keys() |> Enum.sort()

    %Request{
      kind: :step_syllabus,
      system: system,
      prompt: prompt,
      schema: StepSyllabus.json_schema(known),
      max_tokens: 2048,
      effort: :low,
      parse: &StepSyllabus.parse(&1, known)
    }
  end

  @doc """
  The request that writes one batch of session cards for one topic (2048
  tokens, low effort). `context` is what `Prompts.topic_cards/2` takes; its
  `kinds` are the kinds the answer's cards get, by position.
  """
  @spec topic_cards(PathStep.t(), Prompts.topic_cards_context()) :: Request.t()
  def topic_cards(%PathStep{} = step, context) do
    %{system: system, prompt: prompt} = Prompts.topic_cards(step, context)

    %Request{
      kind: :topic_cards,
      system: system,
      prompt: prompt,
      schema: TopicCards.json_schema(),
      max_tokens: 2048,
      effort: :low,
      parse: &TopicCards.parse(&1, context.kinds)
    }
  end

  @doc """
  The request that explains a replan (1024 tokens, low effort). `diff` is the
  version's stored diff map, `names` maps skill keys to display names.
  """
  @spec explain_replan(map(), %{String.t() => String.t()}, %{
          required(:goal_title) => String.t(),
          required(:version) => pos_integer(),
          optional(:figures) => map()
        }) :: Request.t()
  def explain_replan(diff, names, context) do
    %{system: system, prompt: prompt} = Prompts.explain_replan(diff, names, context)

    %Request{
      kind: :explain_replan,
      system: system,
      prompt: prompt,
      schema: ReplanExplanation.json_schema(),
      max_tokens: 1024,
      effort: :low,
      parse: &ReplanExplanation.parse/1
    }
  end

  @doc """
  The request for a step's three readiness questions (2048 tokens, low
  effort). `names` maps skill keys to display names, `levels` is what the
  learner knows.
  """
  @spec readiness_questions(PathStep.t(), %{String.t() => String.t()}, %{String.t() => 1..4}) ::
          Request.t()
  def readiness_questions(%PathStep{} = step, names, levels) do
    %{system: system, prompt: prompt} = Prompts.readiness_questions(step, names, levels)

    %Request{
      kind: :readiness_questions,
      system: system,
      prompt: prompt,
      schema: Readiness.json_schema(),
      max_tokens: 2048,
      effort: :low,
      parse: &Readiness.parse/1
    }
  end

  @doc """
  The request that grades the learner's answers to `readiness`'s questions
  (2048 tokens, low effort). The answers are untrusted text.
  """
  @spec readiness_grade(PathStep.t(), Readiness.t(), [String.t()]) :: Request.t()
  def readiness_grade(%PathStep{} = step, %Readiness{questions: questions}, answers)
      when is_list(answers) do
    %{system: system, prompt: prompt} = Prompts.readiness_grade(step, questions, answers)

    %Request{
      kind: :readiness_grade,
      system: system,
      prompt: prompt,
      schema: ReadinessGrade.json_schema(),
      max_tokens: 2048,
      effort: :low,
      parse: &ReadinessGrade.parse/1
    }
  end

  @doc """
  The request that drafts a skill map for `topic`, a field outside the
  catalog (4096 tokens, medium effort, and its own 60 s deadline: a whole map
  takes longer than the other calls' answers).
  """
  @spec draft_domain_pack(String.t()) :: Request.t()
  def draft_domain_pack(topic) when is_binary(topic) do
    %{system: system, prompt: prompt} = Prompts.draft_domain_pack(topic)

    %Request{
      kind: :draft_domain_pack,
      system: system,
      prompt: prompt,
      schema: DomainDraft.json_schema(),
      max_tokens: 4096,
      effort: :medium,
      timeout_ms: 60_000,
      parse: &DomainDraft.parse(&1, topic)
    }
  end
end
