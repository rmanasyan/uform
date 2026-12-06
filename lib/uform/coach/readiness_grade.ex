defmodule Uform.Coach.ReadinessGrade do
  @moduledoc """
  The grade of a readiness check: `pass` (required) and up to three
  `feedback` sentences, each cut to 300 characters. `parse/1` validates the
  decoded JSON.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.Text

  @max_feedback 3
  @max_text 300

  @primary_key false
  embedded_schema do
    field :pass, :boolean
    field :feedback, {:array, :string}, default: []
  end

  @type t :: %__MODULE__{pass: boolean(), feedback: [String.t()]}

  @doc "The JSON schema the model's answer must fit."
  @spec json_schema() :: map()
  def json_schema do
    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => ["pass", "feedback"],
      "properties" => %{
        "pass" => %{"type" => "boolean"},
        "feedback" => %{"type" => "array", "items" => %{"type" => "string"}}
      }
    }
  end

  @doc "Clamps and validates the decoded answer."
  @spec parse(term()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json) do
    %__MODULE__{}
    |> cast(clamp(json), [:pass, :feedback])
    |> validate_required([:pass])
    |> apply_action(:validate)
  end

  def parse(_other) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  defp clamp(%{"feedback" => feedback} = json) when is_list(feedback) do
    clamped =
      for item <- feedback,
          is_binary(item),
          String.trim(item) != "",
          do: Text.clamp(String.trim(item), @max_text)

    %{json | "feedback" => Enum.take(clamped, @max_feedback)}
  end

  defp clamp(json), do: json
end
