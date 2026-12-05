defmodule Uform.Skills.Affinity do
  @moduledoc """
  A soft transfer edge: knowing `from` shortens learning `to` by `factor`
  (`0 < factor <= 0.6`). The `note` says what carries over, in one sentence.
  """

  @enforce_keys [:from, :to, :factor, :note]
  defstruct [:from, :to, :factor, :note]

  @type t :: %__MODULE__{
          from: String.t(),
          to: String.t(),
          factor: float(),
          note: String.t()
        }
end
