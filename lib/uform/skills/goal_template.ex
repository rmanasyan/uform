defmodule Uform.Skills.GoalTemplate do
  @moduledoc """
  A named goal (role, project or stack) with the targets it implies.
  """

  alias Uform.Planning.Target

  @enforce_keys [:key, :kind, :title]
  defstruct key: nil, kind: nil, title: nil, targets: []

  @type t :: %__MODULE__{
          key: String.t(),
          kind: :role | :project | :stack,
          title: String.t(),
          targets: [Target.t()]
        }
end
