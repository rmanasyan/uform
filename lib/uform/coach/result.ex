defmodule Uform.Coach.Result do
  @moduledoc """
  What a coach call returns. `status` says where `value` came from: the model
  (`:ai`), the last good answer kept after a failure (`:cached`), or the
  deterministic fallback (`:fallback`). `reason` is why the model gave nothing
  usable, and `model` is the model that answered.
  """

  alias Uform.LLM.Error

  @enforce_keys [:status]
  defstruct [:status, :value, :reason, :model]

  @type t :: %__MODULE__{
          status: :ai | :cached | :fallback,
          value: term(),
          reason: Error.reason() | nil,
          model: String.t() | nil
        }
end
