defmodule Uform.Planning.Target do
  @moduledoc """
  A skill the learner should reach at `level` (1..4), and how much it matters.
  `origin` records who asked for it.
  """

  @enforce_keys [:key, :level]
  defstruct key: nil, level: nil, importance: :core, origin: :template

  @type t :: %__MODULE__{
          key: String.t(),
          level: 1..4,
          importance: :core | :recommended,
          origin: :template | :ai | :keywords | :user
        }
end
