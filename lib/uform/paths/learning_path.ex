defmodule Uform.Paths.LearningPath do
  @moduledoc """
  One version of a learner's path. A profile has at most one `:active` path;
  replanning marks it `:superseded` and inserts `version + 1`.

  `total_minutes` and `finish_on` are the pending minutes and the finish date
  at generation, under the profile's own pace. They are a snapshot; use
  `Uform.Paths.progress/2` for dates from today. `budget_snapshot` is the
  availability the path was built with, and `diff` (JSON-safe, nil for
  version 1) is what changed from the previous version.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Paths.{PathStep, StudySession}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "learning_paths" do
    field :version, :integer
    field :status, Ecto.Enum, values: [:active, :superseded], default: :active
    field :total_minutes, :integer
    field :finish_on, :date
    field :budget_snapshot, :map, default: %{}
    field :diff, :map

    belongs_to :profile, Uform.Profiles.Profile
    belongs_to :goal, Uform.Profiles.Goal
    has_many :steps, PathStep, foreign_key: :path_id
    has_many :study_sessions, StudySession, foreign_key: :path_id

    timestamps(type: :utc_datetime)
  end

  @doc "Validates a new path version; `steps` are put by the caller."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = path, attrs) do
    path
    |> cast(attrs, [:version, :status, :total_minutes, :finish_on, :budget_snapshot, :diff])
    |> validate_required([:version, :status, :total_minutes])
    |> validate_number(:version, greater_than_or_equal_to: 1)
    |> validate_number(:total_minutes, greater_than_or_equal_to: 0)
    |> unique_constraint(:profile_id, name: :learning_paths_one_active_index)
    |> unique_constraint([:profile_id, :version])
  end
end
