defmodule Uform.Planning.Plan do
  @moduledoc """
  An ordered learning path: `steps` in study order (prerequisites first),
  `skipped` steps too small to schedule, and the total of the steps' minutes.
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
