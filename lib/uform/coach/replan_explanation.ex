defmodule Uform.Coach.ReplanExplanation do
  @moduledoc """
  The coach's plain-words account of what a replan changed: one to four short
  sentences. `parse/1` validates the decoded JSON, drops blank items, keeps at
  most four and cuts each to 300 characters; it rejects an answer with no
  sentence left.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.Text

  @max_sentences 4
  @max_text 300

  @primary_key false
  embedded_schema do
    field :sentences, {:array, :string}, default: []
  end

  @type t :: %__MODULE__{sentences: [String.t()]}

  @doc "The JSON schema the model's answer must fit."
  @spec json_schema() :: map()
  def json_schema do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["sentences"],
      "properties" => %{
        "sentences" => %{"type" => "array", "items" => %{"type" => "string"}}
      }
    }
  end

  @doc "Clamps and validates the decoded answer."
  @spec parse(term()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json) do
    %__MODULE__{}
    |> cast(clamp(json), [:sentences])
    |> validate_sentences()
    |> apply_action(:validate)
  end

  def parse(_other) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  defp validate_sentences(changeset) do
    case get_field(changeset, :sentences) do
      [_ | _] -> changeset
      _ -> add_error(changeset, :sentences, "has no sentence")
    end
  end

  defp clamp(%{"sentences" => sentences} = json) when is_list(sentences) do
    clamped =
      for sentence <- sentences,
          is_binary(sentence),
          String.trim(sentence) != "",
          do: Text.clamp(String.trim(sentence), @max_text)

    %{json | "sentences" => Enum.take(clamped, @max_sentences)}
  end

  defp clamp(json), do: json
end
