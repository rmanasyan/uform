defmodule Uform.Paths.StudySession do
  @moduledoc """
  Study time logged against a path: a `:done` session names the step's skill
  (`skill_key`, `to_level` of the step at the time) and its `minutes` (at
  most `max_minutes/0`); a `:missed` day has no skill and zero minutes, and
  is recorded at most once per path and date.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "study_sessions" do
    field :skill_key, :string
    field :to_level, :integer
    field :on_date, :date
    field :minutes, :integer, default: 0
    field :status, Ecto.Enum, values: [:planned, :done, :missed]

    belongs_to :path, Uform.Paths.LearningPath
    belongs_to :step, Uform.Paths.PathStep

    timestamps(type: :utc_datetime)
  end

  @max_minutes 600

  @doc "The most minutes one session can log (ten hours)."
  @spec max_minutes() :: pos_integer()
  def max_minutes, do: @max_minutes

  @doc """
  Validates a session. A `:done` session needs a skill and 1 to
  `max_minutes/0` minutes; a `:missed` day has zero.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = session, attrs) do
    session
    |> cast(attrs, [:skill_key, :to_level, :on_date, :minutes, :status])
    |> validate_required([:on_date, :status])
    |> validate_number(:minutes, greater_than_or_equal_to: 0, less_than_or_equal_to: @max_minutes)
    |> validate_done()
    |> check_constraint(:minutes, name: :done_has_minutes)
    |> check_constraint(:minutes, name: :minutes_max)
    |> unique_constraint(:on_date, name: :study_sessions_one_missed_per_day_index)
  end

  defp validate_done(changeset) do
    if get_field(changeset, :status) == :done do
      changeset
      |> validate_required([:skill_key])
      |> validate_number(:minutes, greater_than: 0)
    else
      changeset
    end
  end
end
