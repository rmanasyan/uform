defmodule Uform.LLM.Request do
  @moduledoc """
  One model call: what to ask, the JSON schema the answer must fit, a token limit
  and the function that turns the decoded JSON into a validated value.
  """

  @kinds [
    :interpret_goal,
    :transfer_notes,
    :step_syllabus,
    :topic_cards,
    :explain_replan,
    :readiness_questions,
    :readiness_grade
  ]

  @enforce_keys [:kind, :system, :prompt, :schema, :max_tokens]
  defstruct [
    :kind,
    :system,
    :prompt,
    :schema,
    :max_tokens,
    user_id: nil,
    effort: :low,
    parse: &__MODULE__.identity/1
  ]

  @type kind ::
          :interpret_goal
          | :transfer_notes
          | :step_syllabus
          | :topic_cards
          | :explain_replan
          | :readiness_questions
          | :readiness_grade

  @type t :: %__MODULE__{
          kind: kind(),
          system: String.t(),
          prompt: String.t(),
          schema: map(),
          max_tokens: pos_integer(),
          user_id: Ecto.UUID.t() | nil,
          effort: :low | :medium,
          parse: (map() -> {:ok, term()} | {:error, term()})
        }

  @doc "The kinds of call the app makes."
  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @doc false
  @spec identity(map()) :: {:ok, map()}
  def identity(json), do: {:ok, json}
end
