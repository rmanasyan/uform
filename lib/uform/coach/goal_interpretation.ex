defmodule Uform.Coach.GoalInterpretation do
  @moduledoc """
  The model's reading of a free-text goal: a kind, a title and catalog skills
  with a target level each, plus the terms it could not map to the catalog.

  `parse/2` validates the decoded JSON against the skill graph and clamps what
  can be clamped (lengths, duplicates, counts); it rejects what can't be
  trusted (unknown keys, levels outside 1..4, no skills).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.{Schema, Text}
  alias Uform.Planning.Target
  alias Uform.Skills.{GoalTemplate, Graph}

  @kinds [:role, :project, :stack]
  @importances [:core, :recommended]
  @max_skills 15
  @max_terms 5
  @max_title 120

  @primary_key false
  embedded_schema do
    field :kind, Ecto.Enum, values: @kinds
    field :title, :string
    field :unknown_terms, {:array, :string}, default: []

    embeds_many :skills, Skill, primary_key: false do
      field :key, :string
      field :target_level, :integer
      field :importance, Ecto.Enum, values: [:core, :recommended]
      field :why, :string
    end
  end

  @type t :: %__MODULE__{
          kind: :role | :project | :stack,
          title: String.t(),
          unknown_terms: [String.t()],
          skills: [map()]
        }

  @doc """
  The JSON schema the model's answer must fit, with `graph`'s keys as the key
  enum. Properties go out in order (`Uform.Coach.Schema.object/1`): the goal's
  kind and title before its skills, and each skill's key before its level,
  importance and reason.
  """
  @spec json_schema(Graph.t()) :: map()
  def json_schema(%Graph{} = graph) do
    skill =
      Schema.object([
        {"key", %{"type" => "string", "enum" => graph.skills |> Map.keys() |> Enum.sort()}},
        {"target_level", %{"type" => "integer", "enum" => [1, 2, 3, 4]}},
        {"importance",
         %{"type" => "string", "enum" => Enum.map(@importances, &Atom.to_string/1)}},
        {"why", %{"type" => "string"}}
      ])

    Schema.object([
      {"kind", %{"type" => "string", "enum" => Enum.map(@kinds, &Atom.to_string/1)}},
      {"title", %{"type" => "string"}},
      {"skills", %{"type" => "array", "items" => skill}},
      {"unknown_terms", %{"type" => "array", "items" => %{"type" => "string"}}}
    ])
  end

  @doc """
  Clamps and validates the decoded answer against `graph`. When the answer's
  title is blank and `goal_text` is given, the title is the learner's goal text
  clamped to the title limit; without `goal_text` a blank title is an error.
  """
  @spec parse(map(), Graph.t(), String.t() | nil) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(json, graph, goal_text \\ nil)

  def parse(%{} = json, %Graph{} = graph, goal_text) do
    %__MODULE__{}
    |> cast(json |> clamp() |> title_fallback(goal_text), [:kind, :title, :unknown_terms])
    |> validate_required([:kind, :title])
    |> cast_embed(:skills, required: true, with: &skill_changeset(&1, &2, graph))
    |> apply_action(:validate)
  end

  def parse(_other, %Graph{}, _goal_text) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  @doc """
  Whether the reading is `template` itself: its title (trimmed, any case)
  and exactly its skills at its levels and importance, which order the plan
  and decide what a tight budget drops. Adopting such a reading would only
  swap the template for an equal goal of its own.
  """
  @spec matches_template?(t(), GoalTemplate.t()) :: boolean()
  def matches_template?(%__MODULE__{title: title, skills: skills}, %GoalTemplate{} = template) do
    normalize(title) == normalize(template.title) and
      MapSet.new(skills, &{&1.key, &1.target_level, &1.importance}) ==
        MapSet.new(template.targets, &{&1.key, &1.level, &1.importance})
  end

  defp normalize(title), do: title |> String.trim() |> String.downcase()

  @doc "The planner targets for the skills, each marked with `origin`."
  @spec to_targets(t(), :ai | :keywords) :: [Target.t()]
  def to_targets(%__MODULE__{skills: skills}, origin) when origin in [:ai, :keywords] do
    Enum.map(skills, fn s ->
      %Target{key: s.key, level: s.target_level, importance: s.importance, origin: origin}
    end)
  end

  defp skill_changeset(skill, params, graph) do
    skill
    |> cast(params, [:key, :target_level, :importance, :why])
    |> validate_required([:key, :target_level, :importance])
    |> validate_inclusion(:key, Map.keys(graph.skills))
    |> validate_number(:target_level, greater_than_or_equal_to: 1, less_than_or_equal_to: 4)
  end

  defp clamp(json) do
    %{
      "kind" => json["kind"],
      "title" => json["title"] |> text() |> cut(@max_title),
      "unknown_terms" => terms(json["unknown_terms"]),
      "skills" => skills(json["skills"])
    }
  end

  defp title_fallback(%{"title" => ""} = params, goal_text) when is_binary(goal_text),
    do: %{params | "title" => goal_text |> text() |> cut(@max_title)}

  defp title_fallback(params, _goal_text), do: params

  defp skills(list) when is_list(list) do
    list
    |> Enum.filter(&is_map/1)
    |> Enum.uniq_by(& &1["key"])
    |> Enum.take(@max_skills)
    |> Enum.map(&Map.put(&1, "why", &1["why"] |> text() |> cut(200)))
  end

  defp skills(_), do: []

  defp terms(list) when is_list(list) do
    list
    |> Enum.map(&(&1 |> text() |> cut(60)))
    |> Enum.reject(&(&1 == ""))
    |> Enum.take(@max_terms)
  end

  defp terms(_), do: []

  defp text(value) when is_binary(value), do: String.trim(value)
  defp text(_), do: ""

  defp cut(string, max), do: Text.clamp(string, max)
end
