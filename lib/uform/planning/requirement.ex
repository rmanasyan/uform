defmodule Uform.Planning.Requirement do
  @moduledoc """
  A skill the learner needs at `target` level, where they are now (`current`),
  how much it matters, and why it is needed (`:goal` or a prerequisite of
  another skill).
  """

  @enforce_keys [:key, :current, :target, :importance, :reasons]
  defstruct [:key, :current, :target, :importance, :reasons]

  @type reason :: :goal | {:prerequisite_of, String.t()}
  @type t :: %__MODULE__{
          key: String.t(),
          current: 0..4,
          target: 1..4,
          importance: :core | :recommended,
          reasons: [reason()]
        }
end
