defmodule Uform.Coach.Requests do
  @moduledoc """
  One `Uform.LLM.Request` builder per coach call: prompt, schema, token limit
  and the parser that validates the answer. Pure.
  """

  alias Uform.Coach.{GoalInterpretation, Prompts}
  alias Uform.LLM.Request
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
      parse: &GoalInterpretation.parse(&1, graph)
    }
  end
end
