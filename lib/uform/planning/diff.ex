defmodule Uform.Planning.Diff do
  @moduledoc """
  What changed between two plans: step keys `added`, `removed` and truly
  `moved`, the change in pending minutes, and the shift in finish date.
  """

  @enforce_keys [:added, :removed, :moved, :delta_minutes, :delta_finish_days]
  defstruct [:added, :removed, :moved, :delta_minutes, :delta_finish_days]

  @type t :: %__MODULE__{
          added: [String.t()],
          removed: [String.t()],
          moved: [String.t()],
          delta_minutes: integer(),
          delta_finish_days: integer() | nil
        }
end
