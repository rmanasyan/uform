defmodule Uform.Planning.Plan do
  @moduledoc """
  An ordered learning path: `steps` in study order (prerequisites first) and
  `skipped` steps too small to schedule.

  `total_minutes` is the minutes still to study,
  `Uform.Planning.Step.pending_minutes/1` over `steps`: every step of a
  fresh plan from `Uform.Planning.Planner.plan/4`, and only the pending ones
  after `Uform.Planning.Replanner.rebase/2` puts done steps in front.
  """

  alias Uform.Planning.Step

  @enforce_keys [:steps, :skipped, :total_minutes]
  defstruct [:steps, :skipped, :total_minutes]

  @type t :: %__MODULE__{
          steps: [Step.t()],
          skipped: [Step.t()],
          total_minutes: non_neg_integer()
        }
end
