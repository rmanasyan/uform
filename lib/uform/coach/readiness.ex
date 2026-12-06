defmodule Uform.Coach.Readiness do
  @moduledoc """
  The readiness check's three questions for one step. Each has a `prompt` for
  the learner and `look_for`, what a good answer covers, which the grader and
  the grading fallback both use.

  `parse/1` validates the decoded JSON: it keeps the first three questions,
  cuts every string to 300 characters and rejects an answer with fewer than
  three usable questions.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.Text

  @count 3
  @max_text 300

  @primary_key false
  embedded_schema do
    embeds_many :questions, Question, primary_key: false do
      field :prompt, :string
      field :look_for, :string
    end
  end

  @type t :: %__MODULE__{questions: [%{prompt: String.t(), look_for: String.t()}]}

  @doc "How many questions a check has."
  @spec count() :: pos_integer()
  def count, do: @count

  @doc """
  The JSON schema the model's answer must fit. Each question's properties go
  out in order, `prompt` before `look_for`: the model fills them in that
  order, and asked for `look_for` first it sometimes sent one blank item.
  """
  @spec json_schema() :: map()
  def json_schema do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["questions"],
      "properties" => %{
        "questions" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["prompt", "look_for"],
            "properties" =>
              Jason.OrderedObject.new([
                {"prompt", %{"type" => "string"}},
                {"look_for", %{"type" => "string"}}
              ])
          }
        }
      }
    }
  end

  @doc "Clamps and validates the decoded answer."
  @spec parse(term()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json) do
    %__MODULE__{}
    |> cast(clamp(json), [])
    |> cast_embed(:questions, with: &question_changeset/2)
    |> validate_count()
    |> apply_action(:validate)
  end

  def parse(_other) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  defp question_changeset(question, attrs) do
    question
    |> cast(attrs, [:prompt, :look_for])
    |> validate_required([:prompt, :look_for])
  end

  defp validate_count(changeset) do
    case get_field(changeset, :questions) do
      questions when is_list(questions) and length(questions) == @count -> changeset
      _ -> add_error(changeset, :questions, "needs #{@count} questions")
    end
  end

  # keeps the first three; a malformed item stays for the changeset to reject
  defp clamp(%{"questions" => questions} = json) when is_list(questions) do
    %{json | "questions" => questions |> Enum.take(@count) |> Enum.map(&clamp_question/1)}
  end

  defp clamp(json), do: json

  defp clamp_question(%{} = question) do
    Map.new(question, fn
      {key, value} when key in ["prompt", "look_for"] and is_binary(value) ->
        {key, Text.clamp(String.trim(value), @max_text)}

      other ->
        other
    end)
  end

  defp clamp_question(other), do: other
end
