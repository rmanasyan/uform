defmodule Uform.Planning.Outcome do
  @moduledoc """
  What `Uform.Planning.build/1` works out for one learner and goal: the gap
  `analysis`, the ordered `plan`, and the plan scheduled at every pace.

  `paces` has the keys `:sprint`, `:steady` and `:gentle`; each value is a
  `Uform.Planning.Scheduler.schedule/3` result, so a pace with no study time
  is `{:error, :no_study_time}`.
  """

  alias Uform.Planning.{GapAnalysis, Plan, Scheduler}

  @enforce_keys [:analysis, :plan, :paces]
  defstruct [:analysis, :plan, :paces]

  @type t :: %__MODULE__{
          analysis: GapAnalysis.t(),
          plan: Plan.t(),
          paces: Scheduler.paces()
        }
end
