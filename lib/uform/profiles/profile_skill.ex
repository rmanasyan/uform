defmodule Uform.Profiles.ProfileSkill do
  @moduledoc "A skill the learner already has, at a level 0..4."

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Profiles.SkillKey
  alias Uform.Skills.Graph

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "profile_skills" do
    field :skill_key, :string
    field :level, :integer
    field :years, :float

    belongs_to :profile, Uform.Profiles.Profile

    timestamps(type: :utc_datetime)
  end

  @doc "Casts and validates a skill row; `skill_key` must exist in `graph`."
  @spec changeset(t(), map(), Graph.t()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = skill, attrs, %Graph{} = graph) do
    skill
    |> cast(attrs, [:skill_key, :level, :years])
    |> validate_required([:skill_key, :level])
    |> validate_number(:level, greater_than_or_equal_to: 0, less_than_or_equal_to: 4)
    |> validate_number(:years, greater_than_or_equal_to: 0, message: "Years can't be negative.")
    |> SkillKey.validate(:skill_key, graph)
    |> unique_constraint(:skill_key, name: :profile_skills_profile_id_skill_key_index)
  end
end
