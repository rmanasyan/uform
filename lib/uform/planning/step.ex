defmodule Uform.Planning.Step do
  @moduledoc """
  One step of a learning path: raise `key` from level `from` to level `to`.

  Carries the estimate's factors so the UI can explain the minutes. `requires`
  lists prerequisite keys that are steps of the same plan. `position` is the
  1-based order in the plan, or `nil` for skipped steps.
  """

  @enforce_keys [:key, :name, :from, :to, :minutes, :importance]
  defstruct key: nil,
            name: nil,
            from: nil,
            to: nil,
            minutes: nil,
            discount: 0.0,
            transfer_from: nil,
            transfer_note: nil,
            importance: :core,
            reasons: [],
            requires: [],
            status: :pending,
            position: nil

  @type t :: %__MODULE__{
          key: String.t(),
          name: String.t(),
          from: 0..3,
          to: 1..4,
          minutes: non_neg_integer(),
          discount: float(),
          transfer_from: String.t() | nil,
          transfer_note: String.t() | nil,
          importance: :core | :recommended,
          reasons: [Uform.Planning.Requirement.reason()],
          requires: [String.t()],
          status: :pending | :done | :skipped,
          position: pos_integer() | nil
        }
end
