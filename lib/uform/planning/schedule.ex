defmodule Uform.Planning.Schedule do
  @moduledoc """
  A path laid out on the calendar: dated `sessions`, the `finish_on` date
  (`nil` for an empty path), and how it relates to the deadline.

  `fits_deadline` is `nil` when there is no deadline. `suggestions` is empty
  unless the path misses its deadline; then it holds, in this order:

    * `{:switch_pace, pace, finish_on}` for each faster pace that fits;
    * `{:drop_recommended, minutes_saved, finish_on}` when recommended steps
      are pending: the finish date without them, `nil` if nothing is left;
    * `{:extend_deadline, finish_on}`.
  """

  alias Uform.Planning.Availability

  @enforce_keys [:sessions, :finish_on, :total_minutes, :daily_minutes, :pace]
  defstruct sessions: [],
            finish_on: nil,
            total_minutes: 0,
            daily_minutes: 0,
            pace: :steady,
            fits_deadline: nil,
            suggestions: []

  @type session :: %{date: Date.t(), step_key: String.t(), minutes: pos_integer()}

  @type suggestion ::
          {:switch_pace, Availability.pace(), Date.t()}
          | {:drop_recommended, minutes_saved :: pos_integer(), finish_on :: Date.t() | nil}
          | {:extend_deadline, Date.t()}

  @type t :: %__MODULE__{
          sessions: [session()],
          finish_on: Date.t() | nil,
          total_minutes: non_neg_integer(),
          daily_minutes: pos_integer(),
          pace: Availability.pace(),
          fits_deadline: boolean() | nil,
          suggestions: [suggestion()]
        }
end
