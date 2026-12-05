defmodule Uform.Planning.Availability do
  @moduledoc """
  How much real time a learner has: `weekly_minutes` spread over `study_days`
  (ISO weekdays, 1 = Monday .. 7 = Sunday), in sessions of at most
  `session_minutes`, at a `pace`, optionally aiming at a `deadline`.
  """

  @enforce_keys [:weekly_minutes, :study_days]
  defstruct weekly_minutes: nil,
            session_minutes: 20,
            study_days: [],
            pace: :steady,
            deadline: nil

  @type pace :: :sprint | :steady | :gentle

  @type t :: %__MODULE__{
          weekly_minutes: non_neg_integer(),
          session_minutes: pos_integer(),
          study_days: [1..7],
          pace: pace(),
          deadline: Date.t() | nil
        }
end
