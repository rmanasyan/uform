defmodule Uform.Paths.LearningPath do
  @moduledoc """
  One version of a learner's path. A profile has at most one `:active` path;
  replanning marks it `:superseded` and inserts `version + 1`.

  `total_minutes` and `finish_on` are the pending minutes and the finish date
  at generation, under the profile's own pace. They are a snapshot; use
  `Uform.Paths.progress/2` for dates from today. `budget_snapshot` is the
  availability the path was built with, and `diff` (JSON-safe, nil for
  version 1) is what changed from the previous version. `coach` holds the last
  good explanation of that change (`Uform.Coach.explain_replan/4`); it is
  never cast.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Paths.{PathStep, StudySession}
  alias Uform.Planning.Availability

  @paces Map.new([:sprint, :steady, :gentle], &{Atom.to_string(&1), &1})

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
    field :coach, :map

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

  @doc "The JSON-safe `budget_snapshot` for `availability`."
  @spec budget_snapshot(Availability.t()) :: map()
  def budget_snapshot(%Availability{} = availability) do
    %{
      "weekly_minutes" => availability.weekly_minutes,
      "session_minutes" => availability.session_minutes,
      "study_days" => availability.study_days,
      "pace" => Atom.to_string(availability.pace),
      "deadline" => availability.deadline && Date.to_iso8601(availability.deadline)
    }
  end

  @doc """
  A stored `diff`'s added and removed steps, with each skill whose target
  level changed paired up. Steps are told apart by skill and target level, so
  a replan that moves Ecto's target from 2 to 3 stores Ecto in both groups;
  here it is one `changed` entry, `%{"key", "from", "to"}`, and in neither
  of the others. A version normally holds one pending step per skill; if a
  restored skip left two, the later removed one is the `from`.

  ## Examples

      iex> Uform.Paths.LearningPath.level_changes(%{
      ...>   "added" => [%{"key" => "ecto", "to" => 3}],
      ...>   "removed" => [%{"key" => "ecto", "to" => 2}, %{"key" => "sql", "to" => 1}]
      ...> })
      %{changed: [%{"key" => "ecto", "from" => 2, "to" => 3}], added: [], removed: [%{"key" => "sql", "to" => 1}]}
  """
  @spec level_changes(map()) :: %{changed: [map()], added: [map()], removed: [map()]}
  def level_changes(diff) when is_map(diff) do
    added = List.wrap(diff["added"])
    removed = List.wrap(diff["removed"])
    removed_to = Map.new(removed, &{&1["key"], &1["to"]})

    changed =
      for %{"key" => key, "to" => to} <- added,
          {:ok, from} <- [Map.fetch(removed_to, key)],
          do: %{"key" => key, "from" => from, "to" => to}

    keys = MapSet.new(changed, & &1["key"])

    %{
      changed: changed,
      added: Enum.reject(added, &MapSet.member?(keys, &1["key"])),
      removed: Enum.reject(removed, &MapSet.member?(keys, &1["key"]))
    }
  end

  @doc "The availability this version was planned with, read back from its `budget_snapshot`."
  @spec availability(t()) :: Availability.t()
  def availability(%__MODULE__{budget_snapshot: snapshot}) do
    %Availability{
      weekly_minutes: Map.fetch!(snapshot, "weekly_minutes"),
      session_minutes: Map.fetch!(snapshot, "session_minutes"),
      study_days: Map.fetch!(snapshot, "study_days"),
      pace: Map.fetch!(@paces, Map.fetch!(snapshot, "pace")),
      deadline: snapshot["deadline"] && Date.from_iso8601!(snapshot["deadline"])
    }
  end
end
