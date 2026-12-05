defmodule Uform.Profiles.GoalSkill do
  @moduledoc """
  A skill a goal targets at `target_level` (1..4).

  An `excluded` row removes the skill from the plan. For a skill that is only
  a derived prerequisite, the exclusion is a row of its own (`origin: :user`,
  `target_level: 1`, `importance: :recommended`); `Uform.Profiles` removes it
  again on include.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Planning.Target
  alias Uform.Profiles.SkillKey
  alias Uform.Skills.Graph

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "goal_skills" do
    field :skill_key, :string
    field :target_level, :integer
    field :origin, Ecto.Enum, values: [:template, :ai, :keywords, :user]
    field :importance, Ecto.Enum, values: [:core, :recommended], default: :core
    field :excluded, :boolean, default: false

    belongs_to :goal, Uform.Profiles.Goal

    timestamps(type: :utc_datetime)
  end

  @doc "Casts and validates a goal skill; `skill_key` must exist in `graph`."
  @spec changeset(t(), map(), Graph.t()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = goal_skill, attrs, %Graph{} = graph) do
    goal_skill
    |> cast(attrs, [:skill_key, :target_level, :origin, :importance, :excluded])
    |> validate_required([:skill_key, :target_level, :origin, :importance])
    |> validate_number(:target_level, greater_than_or_equal_to: 1, less_than_or_equal_to: 4)
    |> SkillKey.validate(:skill_key, graph)
    |> unique_constraint(:skill_key, name: :goal_skills_goal_id_skill_key_index)
  end

  @doc "The planner's `Uform.Planning.Target` for this row."
  @spec to_target(t()) :: Target.t()
  def to_target(%__MODULE__{} = gs) do
    %Target{
      key: gs.skill_key,
      level: gs.target_level,
      importance: gs.importance,
      origin: gs.origin
    }
  end
end
