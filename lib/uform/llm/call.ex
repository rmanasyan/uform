defmodule Uform.LLM.Call do
  @moduledoc """
  One row of the `llm_calls` log: a model call, or a call the facade refused
  before it left the app. It holds no prompt or answer text, only what the
  budget and the dev dashboard need.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias Uform.LLM.{Error, Request}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "llm_calls" do
    field :kind, Ecto.Enum, values: Request.kinds()
    field :model, :string
    field :input_tokens, :integer, default: 0
    field :output_tokens, :integer, default: 0
    field :latency_ms, :integer
    field :outcome, Ecto.Enum, values: [:ok, :error]
    field :error_reason, Ecto.Enum, values: Error.reasons()
    belongs_to :user, Uform.Accounts.User

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @type t :: %__MODULE__{}

  @doc "Validates a call row. `inserted_at` is castable so tests can place rows on a day."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(call, attrs) do
    call
    |> cast(attrs, [
      :user_id,
      :kind,
      :model,
      :input_tokens,
      :output_tokens,
      :latency_ms,
      :outcome,
      :error_reason,
      :inserted_at
    ])
    |> validate_required([:kind, :outcome])
    |> validate_number(:input_tokens, greater_than_or_equal_to: 0)
    |> validate_number(:output_tokens, greater_than_or_equal_to: 0)
    |> foreign_key_constraint(:user_id)
  end
end
