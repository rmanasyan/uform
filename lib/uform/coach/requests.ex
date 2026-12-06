defmodule Uform.Coach.Requests do
  @moduledoc """
  One `Uform.LLM.Request` builder per coach call: prompt, schema, token limit
  and the parser that validates the answer. Pure.
  """

  alias Uform.Coach.{GoalInterpretation, Prompts, ReplanExplanation, TransferNotes}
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
end
