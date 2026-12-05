defmodule Uform.Planning.Step do
  @moduledoc """
  One step of a learning path: raise `key` from level `from` to level `to`.

  Carries every factor of its estimate so the UI can explain the minutes:
  `base_minutes` (level bands × complexity, before transfer and experience),
  the transfer `discount` with its source and note, and `experience_factor`.
  `base_minutes - minutes` is the time transfer and experience save, and
  `base_minutes` is the baseline for clamping later adjustments. Skipped
  steps keep their estimate too.

  `requires` lists prerequisite keys that are steps of the same plan.
  `position` is the 1-based order in the plan, or `nil` for skipped steps.
  """

  @enforce_keys [:key, :name, :from, :to, :minutes, :base_minutes, :importance]
  defstruct @enforce_keys ++
              [
                discount: 0.0,
                transfer_from: nil,
                transfer_note: nil,
                experience_factor: 1.0,
                reasons: [],
                requires: [],
                status: :pending,
                position: nil
              ]

  @type t :: %__MODULE__{
          key: String.t(),
          name: String.t(),
          from: 0..3,
          to: 1..4,
          minutes: non_neg_integer(),
          base_minutes: non_neg_integer(),
          discount: float(),
          transfer_from: String.t() | nil,
          transfer_note: String.t() | nil,
          experience_factor: float(),
          importance: :core | :recommended,
          reasons: [Uform.Planning.Requirement.reason()],
          requires: [String.t()],
          status: :pending | :done | :skipped,
          position: pos_integer() | nil
        }

  @typedoc "A step's identity: its skill key and target level."
  @type id :: {String.t(), 1..4}

  @doc """
  The step's identity, `{key, to}`.

  A fresh plan holds at most one step per key, but after
  `Uform.Planning.Replanner.rebase/2` a done step and the pending step that
  raises the same skill further share a key, so steps are told apart by key
  and target level. A step whose starting level or estimate changed keeps
  its identity.

      iex> step = %Uform.Planning.Step{key: "elixir", name: "Elixir", from: 3, to: 4,
      ...>   minutes: 900, base_minutes: 1000, importance: :core}
      iex> Uform.Planning.Step.id(step)
      {"elixir", 4}
  """
  @spec id(t()) :: id()
  def id(%__MODULE__{key: key, to: to}), do: {key, to}

  @doc """
  The minutes still to study: the sum over `:pending` steps. Done and
  skipped steps count as zero. Plans, schedules and diffs all total their
  steps this way.
  """
  @spec pending_minutes([t()]) :: non_neg_integer()
  def pending_minutes(steps) do
    steps
    |> Enum.filter(&(&1.status == :pending))
    |> Enum.sum_by(& &1.minutes)
  end
end
