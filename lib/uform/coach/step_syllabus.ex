defmodule Uform.Coach.StepSyllabus do
  @moduledoc """
  The coach's ordered topic list for one path step: each topic has a title, a
  goal, a share of the step's sessions and an optional carry-over from a skill
  the learner knows.

  `parse/2` validates the decoded JSON and clamps what can be clamped (text
  lengths, the topic count, `sessions`, surplus carry-overs) and drops a topic
  with a blank title or goal; it rejects what can't be trusted (a carry `from`
  outside the known skills, no topic left).
  Code, not the model, re-normalizes `sessions` to the step's real total.

  The schema has no nulls, so "no carry-over" is `from: "none"` with an empty
  note.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.{Schema, Text}

  @caps %{topics: 20, title: 50, goal: 120, note: 200, carries: 4, sessions: 40}

  @primary_key false
  embedded_schema do
    embeds_many :topics, Topic, primary_key: false do
      field :title, :string
      field :goal, :string
      field :sessions, :integer, default: 1

      embeds_one :carry, Carry, primary_key: false do
        field :from, :string
        field :note, :string
      end
    end
  end

  @type t :: %__MODULE__{topics: [map()]}

  @doc """
  The JSON schema the model's answer must fit. A carry's `from` is one of
  `known_keys`, `"experience"` or `"none"`. Properties go out in order
  (`Uform.Coach.Schema.object/1`): title, goal, sessions, then the carry.
  """
  @spec json_schema([String.t()]) :: map()
  def json_schema(known_keys) when is_list(known_keys) do
    carry =
      Schema.object([
        {"from", %{"type" => "string", "enum" => known_keys ++ ["experience", "none"]}},
        {"note", %{"type" => "string"}}
      ])

    topic =
      Schema.object([
        {"title", %{"type" => "string"}},
        {"goal", %{"type" => "string"}},
        {"sessions", %{"type" => "integer"}},
        {"carry", carry}
      ])

    Schema.object([{"topics", %{"type" => "array", "items" => topic}}])
  end

  @doc "Clamps and validates the decoded answer. `known_keys` are the skills a carry may name."
  @spec parse(term(), [String.t()]) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json, known_keys) do
    allowed = ["experience", "none" | known_keys]

    %__MODULE__{}
    |> cast(clamp(json), [])
    |> cast_embed(:topics, required: true, with: &topic_changeset(&1, &2, allowed))
    |> apply_action(:validate)
  end

  def parse(_other, _known_keys) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  @doc ~S|A JSON-safe map with string keys, for storing in `coach["syllabus"]`.|
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{topics: topics}) do
    %{
      "topics" =>
        for t <- topics do
          %{
            "title" => t.title,
            "goal" => t.goal,
            "sessions" => t.sessions,
            "carry" => %{"from" => t.carry.from, "note" => t.carry.note}
          }
        end
    }
  end

  @doc """
  Rebuilds a syllabus from a stored map, unchecked. A stored map was valid
  when it was saved; missing keys fall back to empty values.
  """
  @spec load(map()) :: t()
  def load(%{} = map) do
    %__MODULE__{
      topics:
        for t <- list(map["topics"]) do
          carry = t["carry"] || %{}

          struct!(__MODULE__.Topic,
            title: t["title"],
            goal: t["goal"],
            sessions: t["sessions"] || 1,
            carry:
              struct!(__MODULE__.Topic.Carry,
                from: carry["from"] || "none",
                note: carry["note"] || ""
              )
          )
        end
    }
  end

  defp list(value) when is_list(value), do: value
  defp list(_), do: []

  defp topic_changeset(topic, params, allowed) do
    topic
    |> cast(params, [:title, :goal, :sessions])
    |> validate_required([:title, :goal, :sessions])
    |> cast_embed(:carry, required: true, with: &carry_changeset(&1, &2, allowed))
  end

  defp carry_changeset(carry, params, allowed) do
    carry
    |> cast(params, [:from, :note], empty_values: [])
    |> validate_required([:from])
    |> validate_inclusion(:from, allowed)
  end

  defp clamp(json) do
    topics =
      json["topics"]
      |> maps()
      |> Enum.take(@caps.topics)
      |> Enum.map(&clamp_topic/1)
      |> Enum.reject(&(&1["title"] == "" or &1["goal"] == ""))
      |> limit_carries()

    %{"topics" => topics}
  end

  defp clamp_topic(topic) do
    carry = if is_map(topic["carry"]), do: topic["carry"], else: %{}

    %{
      "title" => text(topic["title"], @caps.title),
      "goal" => text(topic["goal"], @caps.goal),
      "sessions" => sessions(topic["sessions"]),
      "carry" => %{"from" => carry["from"] || "none", "note" => text(carry["note"], @caps.note)}
    }
  end

  # Only the first few real carry-overs stay; a carry with no note says nothing.
  defp limit_carries(topics) do
    {topics, _kept} =
      Enum.map_reduce(topics, 0, fn topic, kept ->
        %{"from" => from, "note" => note} = topic["carry"]

        cond do
          from == "none" -> {none(topic), kept}
          note == "" -> {none(topic), kept}
          kept >= @caps.carries -> {none(topic), kept}
          true -> {topic, kept + 1}
        end
      end)

    topics
  end

  defp none(topic), do: Map.put(topic, "carry", %{"from" => "none", "note" => ""})

  defp sessions(n) when is_integer(n), do: n |> max(1) |> min(@caps.sessions)
  defp sessions(_), do: 1

  defp maps(list) when is_list(list), do: Enum.filter(list, &is_map/1)
  defp maps(_), do: []

  defp text(value, max) when is_binary(value), do: value |> String.trim() |> Text.clamp(max)
  defp text(_, _), do: ""
end
