defmodule Uform.Profiles.Profile do
  @moduledoc """
  A learner's profile: experience, availability and current skill levels.
  Each user has exactly one.

  `timezone` keeps its column default (`"Etc/UTC"`) and is not cast: there is
  no time zone database yet, and context functions take `today` from the
  caller (the LiveView derives it from the browser).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Profiles.{Goal, ProfileSkill}
  alias Uform.Skills.Graph

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "profiles" do
    field :display_name, :string
    field :experience_years, :float, default: 0.0
    field :weekly_minutes, :integer
    field :session_minutes, :integer, default: 20
    field :study_days, {:array, :integer}, default: []
    field :pace, Ecto.Enum, values: [:sprint, :steady, :gentle], default: :steady
    field :deadline, :date
    field :timezone, :string, default: "Etc/UTC"

    belongs_to :user, Uform.Accounts.User
    has_many :skills, ProfileSkill, on_replace: :delete
    has_many :goals, Goal
    has_one :active_goal, Goal, where: [active: true]

    timestamps(type: :utc_datetime)
  end

  @doc "Casts and validates profile fields and the nested `\"skills\"` against `graph`."
  @spec changeset(t(), map(), Graph.t()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = profile, attrs, %Graph{} = graph) do
    profile
    |> cast(attrs, [
      :display_name,
      :experience_years,
      :weekly_minutes,
      :session_minutes,
      :study_days,
      :pace,
      :deadline
    ])
    |> validate_required([
      :experience_years,
      :weekly_minutes,
      :session_minutes,
      :study_days,
      :pace
    ])
    |> validate_length(:display_name, max: 80)
    |> validate_number(:experience_years, greater_than_or_equal_to: 0)
    |> validate_number(:weekly_minutes, greater_than: 0)
    |> validate_number(:session_minutes, greater_than_or_equal_to: 5, less_than_or_equal_to: 120)
    |> validate_study_days()
    |> cast_assoc(:skills, with: &ProfileSkill.changeset(&1, &2, graph))
    |> unique_constraint(:user_id)
    |> check_constraint(:study_days, name: :study_days_valid)
  end

  defp validate_study_days(changeset) do
    case get_field(changeset, :study_days) do
      nil -> changeset
      [] -> add_error(changeset, :study_days, "must include at least one day")
      days -> validate_weekdays(changeset, days)
    end
  end

  defp validate_weekdays(changeset, days) do
    if Enum.all?(days, &(&1 in 1..7)),
      do: changeset,
      else: add_error(changeset, :study_days, "must be weekdays 1 to 7")
  end
end
