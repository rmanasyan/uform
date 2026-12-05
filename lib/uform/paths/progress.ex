defmodule Uform.Paths.Progress do
  @moduledoc """
  Where the learner stands today: the active `path`, the `next_step` (first
  pending by position), counts, `remaining_minutes`, schedules at every pace
  computed from the remaining work and `today`, the `selected` pace (the
  profile's own, so `paces[selected]` is the headline schedule), and the
  number of `missed_this_week` days (ISO week of `today`), the minutes of
  study `logged_today` (on `today`, across path versions). `step_remaining`
  maps each pending step id to its remaining minutes (estimate minus logged).
  """

  alias Uform.Paths.{LearningPath, PathStep}
  alias Uform.Planning.{Availability, Scheduler}

  @enforce_keys [
    :path,
    :next_step,
    :done_count,
    :step_count,
    :remaining_minutes,
    :paces,
    :selected,
    :missed_this_week,
    :logged_today,
    :step_remaining
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          path: LearningPath.t(),
          next_step: PathStep.t() | nil,
          done_count: non_neg_integer(),
          step_count: non_neg_integer(),
          remaining_minutes: non_neg_integer(),
          paces: Scheduler.paces(),
          selected: Availability.pace(),
          missed_this_week: non_neg_integer(),
          logged_today: non_neg_integer(),
          step_remaining: %{Ecto.UUID.t() => non_neg_integer()}
        }
end
