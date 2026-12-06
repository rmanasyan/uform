defmodule Uform.Profiles.Goal do
  @moduledoc """
  What the learner wants to become. A profile keeps its past goals, with at
  most one `active`. `source` says where it came from: a catalog template,
  the AI's or the keyword reading of the learner's words, or a skill map
  for another field (`:pack`, `Uform.Profiles.adopt_pack/2`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Profiles.GoalSkill

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "goals" do
    field :kind, Ecto.Enum, values: [:role, :project, :stack]
    field :title, :string
    field :description, :string
    field :source, Ecto.Enum, values: [:template, :ai, :keywords, :pack]
    field :active, :boolean, default: true

    belongs_to :profile, Uform.Profiles.Profile
    has_many :goal_skills, GoalSkill

    timestamps(type: :utc_datetime)
  end

  @doc "Casts and validates the goal's own fields."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = goal, attrs) do
    goal
    |> cast(attrs, [:kind, :title, :description, :source])
    |> validate_required([:kind, :title, :source])
    |> validate_length(:title, max: 200)
    |> validate_length(:description, max: 2000)
    |> unique_constraint(:profile_id, name: :goals_one_active_index)
  end
end
