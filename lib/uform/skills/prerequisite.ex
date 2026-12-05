defmodule Uform.Skills.Prerequisite do
  @moduledoc """
  A hard edge: to learn `skill` you should first reach `min_level` (1..4) in `requires`.
  """

  @enforce_keys [:skill, :requires, :min_level]
  defstruct [:skill, :requires, :min_level]

  @type t :: %__MODULE__{
          skill: String.t(),
          requires: String.t(),
          min_level: 1..4
        }
end
