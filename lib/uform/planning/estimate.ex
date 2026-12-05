defmodule Uform.Planning.Estimate do
  @moduledoc """
  A time estimate for one requirement, with every factor that produced it so
  the UI can explain the number. Durations are integer minutes.
  """

  @enforce_keys [:minutes, :base_minutes, :discount, :experience_factor, :skip?]
  defstruct [
    :minutes,
    :base_minutes,
    :discount,
    :transfer_from,
    :transfer_note,
    :experience_factor,
    :skip?
  ]

  @type t :: %__MODULE__{
          minutes: non_neg_integer(),
          base_minutes: non_neg_integer(),
          discount: float(),
          transfer_from: String.t() | nil,
          transfer_note: String.t() | nil,
          experience_factor: float(),
          skip?: boolean()
        }
end
