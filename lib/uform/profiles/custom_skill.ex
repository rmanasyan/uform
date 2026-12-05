defmodule Uform.Profiles.CustomSkill do
  @moduledoc """
  A skill a learner (or the AI) adds beyond the catalog. Its key is
  `"u-" <> slug(name)`, unique per user, and it merges into `Profiles.graph/1`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Profiles.SkillKey
  alias Uform.Skills.{Catalog, Graph, Prerequisite, Skill}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "custom_skills" do
    field :key, :string
    field :name, :string
    field :category_key, :string
    field :complexity, :float, default: 1.0
    field :origin, Ecto.Enum, values: [:user, :ai], default: :user

    embeds_many :prerequisites, Edge, on_replace: :delete, primary_key: false do
      field :key, :string
      field :min_level, :integer, default: 2
    end

    belongs_to :user, Uform.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc "Casts and validates a new custom skill against `graph`."
  @spec changeset(t(), map(), Graph.t()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = skill, attrs, %Graph{} = graph) do
    skill
    |> cast(attrs, [:name, :category_key, :complexity])
    |> validate_required([:name, :complexity])
    |> validate_length(:name, max: 80)
    |> validate_number(:complexity, greater_than_or_equal_to: 0.3, less_than_or_equal_to: 1.6)
    |> put_key()
    |> SkillKey.validate(:category_key, graph)
    |> cast_embed(:prerequisites, with: &edge_changeset(&1, &2, graph))
    |> unique_constraint(:name, name: :custom_skills_user_id_key_index, message: "already exists")
  end

  defp put_key(changeset) do
    with name when is_binary(name) <- get_field(changeset, :name),
         slug when slug != "" <- Catalog.slug(name) do
      put_change(changeset, :key, "u-" <> slug)
    else
      "" -> add_error(changeset, :name, "must contain letters or digits")
      _ -> changeset
    end
  end

  defp edge_changeset(edge, attrs, graph) do
    edge
    |> cast(attrs, [:key, :min_level])
    |> validate_required([:key, :min_level])
    |> validate_number(:min_level, greater_than_or_equal_to: 1, less_than_or_equal_to: 4)
    |> SkillKey.validate(:key, graph)
  end

  @doc "This skill as a graph `Uform.Skills.Skill`."
  @spec to_skill(t()) :: Skill.t()
  def to_skill(%__MODULE__{} = cs) do
    %Skill{
      key: cs.key,
      name: cs.name,
      category: cs.category_key,
      complexity: cs.complexity,
      origin: cs.origin
    }
  end

  @doc "This skill's prerequisite edges as graph `Uform.Skills.Prerequisite`s."
  @spec to_prerequisites(t()) :: [Prerequisite.t()]
  def to_prerequisites(%__MODULE__{} = cs) do
    for edge <- cs.prerequisites do
      %Prerequisite{skill: cs.key, requires: edge.key, min_level: edge.min_level}
    end
  end
end
