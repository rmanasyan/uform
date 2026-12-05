defmodule Uform.Planning.Diff do
  @moduledoc """
  What changed between two plans: the steps `added`, `removed` and truly
  `moved`, the change in pending minutes, and the shift in finish date.

  Steps are listed by `Uform.Planning.Step.id/1`, `{key, to}`, which the UI
  renders as the skill name and target level (for example "Elixir → 4").
  """

  alias Uform.Planning.Step

  @enforce_keys [:added, :removed, :moved, :delta_minutes, :delta_finish_days]
  defstruct [:added, :removed, :moved, :delta_minutes, :delta_finish_days]

  @type t :: %__MODULE__{
          added: [Step.id()],
          removed: [Step.id()],
          moved: [Step.id()],
          delta_minutes: integer(),
          delta_finish_days: integer() | nil
        }
end
