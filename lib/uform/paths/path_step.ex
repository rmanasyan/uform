defmodule Uform.Paths.PathStep do
  @moduledoc """
  A stored step of a path version: raise `skill_key` from `from_level` to
  `to_level`. Mirrors `Uform.Planning.Step`, plus status and `done_at`.

  Steps the planner skipped (too small to schedule) are stored with a nil
  `position`. Steps the learner skipped (`Uform.Paths.skip_step/2`) keep
  theirs; like done steps they are `settled?/1` and carry into new versions.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Planning.Step

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "path_steps" do
    field :position, :integer
    field :skill_key, :string
    field :name, :string
    field :from_level, :integer
    field :to_level, :integer
    field :est_minutes, :integer
    field :base_minutes, :integer
    field :discount, :float, default: 0.0
    field :transfer_from, :string
    field :transfer_note, :string
    field :experience_factor, :float, default: 1.0
    field :importance, Ecto.Enum, values: [:core, :recommended]
    field :reasons, {:array, :map}, default: []
    field :requires, {:array, :string}, default: []
    field :status, Ecto.Enum, values: [:pending, :done, :skipped], default: :pending
    field :done_at, :utc_datetime
    field :coach, :map

    belongs_to :path, Uform.Paths.LearningPath

    timestamps(type: :utc_datetime)
  end

  # The planned content of a row: what a replan computes, as opposed to ids,
  # timestamps, `done_at` and coach notes.
  @plan_fields [
    :position,
    :skill_key,
    :name,
    :from_level,
    :to_level,
    :est_minutes,
    :base_minutes,
    :discount,
    :transfer_from,
    :transfer_note,
    :experience_factor,
    :importance,
    :reasons,
    :requires,
    :status
  ]

  @doc """
  Builds a changeset from a core `Step`. Options carry what a row keeps
  across versions: `:done_at` for a done step and `:coach` notes.
  """
  @spec changeset(Step.t(), keyword()) :: Ecto.Changeset.t()
  def changeset(%Step{} = step, opts \\ []) do
    attrs = %{
      position: step.position,
      skill_key: step.key,
      name: step.name,
      from_level: step.from,
      to_level: step.to,
      est_minutes: step.minutes,
      base_minutes: step.base_minutes,
      discount: step.discount,
      transfer_from: step.transfer_from,
      transfer_note: step.transfer_note,
      experience_factor: step.experience_factor,
      importance: step.importance,
      reasons: Enum.map(step.reasons, &encode_reason/1),
      requires: step.requires,
      status: step.status,
      done_at: Keyword.get(opts, :done_at),
      coach: Keyword.get(opts, :coach)
    }

    %__MODULE__{}
    |> cast(attrs, @plan_fields ++ [:done_at, :coach])
    |> validate_required([
      :skill_key,
      :name,
      :from_level,
      :to_level,
      :est_minutes,
      :base_minutes,
      :importance,
      :status
    ])
    |> validate_inclusion(:from_level, 0..3)
    |> validate_inclusion(:to_level, 1..4)
    |> validate_number(:est_minutes, greater_than_or_equal_to: 0)
    |> validate_number(:base_minutes, greater_than_or_equal_to: 0)
    |> unique_constraint([:path_id, :position], name: :path_steps_path_id_position_index)
  end

  @doc """
  The planned content of a row (position, skill, levels, estimate, reasons,
  status), without ids, timestamps, `done_at` or coach notes. Two versions
  with equal plan fields for every row plan the same work.
  """
  @spec plan_fields(t()) :: map()
  def plan_fields(%__MODULE__{} = ps), do: Map.take(ps, @plan_fields)

  @doc """
  Whether the learner settled this step: it is done, or the learner skipped
  it. Settled steps carry into every new version of the path.
  """
  @spec settled?(t()) :: boolean()
  def settled?(%__MODULE__{status: :done}), do: true
  def settled?(%__MODULE__{status: :skipped, position: position}), do: not is_nil(position)
  def settled?(%__MODULE__{}), do: false

  @doc """
  The core `Step` for this row. Pure. A pending step's minutes are what is
  left after `logged_minutes` of study (`max(est_minutes - logged, 0)`);
  done and skipped steps keep their full estimate.
  """
  @spec to_step(t(), non_neg_integer()) :: Step.t()
  def to_step(%__MODULE__{} = ps, logged_minutes) when logged_minutes >= 0 do
    minutes =
      if ps.status == :pending, do: max(ps.est_minutes - logged_minutes, 0), else: ps.est_minutes

    %Step{
      key: ps.skill_key,
      name: ps.name,
      from: ps.from_level,
      to: ps.to_level,
      minutes: minutes,
      base_minutes: ps.base_minutes,
      discount: ps.discount,
      transfer_from: ps.transfer_from,
      transfer_note: ps.transfer_note,
      experience_factor: ps.experience_factor,
      importance: ps.importance,
      reasons: Enum.map(ps.reasons, &decode_reason/1),
      requires: ps.requires,
      status: ps.status,
      position: ps.position
    }
  end

  defp encode_reason(:goal), do: %{"kind" => "goal"}
  defp encode_reason({:prerequisite_of, key}), do: %{"kind" => "prerequisite_of", "key" => key}

  defp decode_reason(%{"kind" => "goal"}), do: :goal
  defp decode_reason(%{"kind" => "prerequisite_of", "key" => key}), do: {:prerequisite_of, key}
end
