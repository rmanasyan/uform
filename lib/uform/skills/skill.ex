defmodule Uform.Skills.Skill do
  @moduledoc """
  A skill in the catalog, identified by a lowercase slug key such as `"reactjs"`.

  Kit skills come verbatim from the kit's `skills.json`; added skills come from
  `extensions.exs` (and later from users or the AI).
  """

  @enforce_keys [:key, :name]
  defstruct key: nil, name: nil, category: nil, complexity: 1.0, origin: :kit, kit_id: nil

  @type t :: %__MODULE__{
          key: String.t(),
          name: String.t(),
          category: String.t() | nil,
          complexity: float(),
          origin: :kit | :added,
          kit_id: integer() | nil
        }
end
