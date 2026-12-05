defmodule Uform.Skills.Skill do
  @moduledoc """
  A skill, identified by a lowercase slug key such as `"reactjs"`.

  `origin` says where it comes from: `:kit` skills come verbatim from the
  kit's `skills.json` and `:added` skills from `extensions.exs` (both compiled
  into the catalog); `:user` and `:ai` skills are custom skills a learner or
  the AI adds, merged into a graph with `Uform.Skills.Graph.put_skills/4`.
  """

  @enforce_keys [:key, :name]
  defstruct key: nil, name: nil, category: nil, complexity: 1.0, origin: :kit, kit_id: nil

  @type t :: %__MODULE__{
          key: String.t(),
          name: String.t(),
          category: String.t() | nil,
          complexity: float(),
          origin: :kit | :added | :user | :ai,
          kit_id: integer() | nil
        }
end
