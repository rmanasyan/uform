defmodule Uform.Skills.Pack.Skill do
  @moduledoc """
  One row of a `Uform.Skills.Pack`: a skill to reach at `level` (1..4), the
  beginner `hours` it takes to get there, and the rows it builds on.

  `id` is a stable row id, not a key: `requires` lists the ids of other rows,
  so renaming a row keeps its edges. `Uform.Skills.Pack.changeset/2` gives a
  row without one a fresh id. `origin` says who added the row, the AI (`:ai`)
  or the learner (`:user`).
  """

  use Ecto.Schema

  @primary_key false
  embedded_schema do
    field :id, :string
    field :name, :string
    field :level, :integer, default: 2
    field :hours, :integer
    field :requires, {:array, :string}, default: []
    field :origin, Ecto.Enum, values: [:ai, :user], default: :user
  end

  @type t :: %__MODULE__{
          id: String.t() | nil,
          name: String.t() | nil,
          level: 1..4,
          hours: pos_integer() | nil,
          requires: [String.t()],
          origin: :ai | :user
        }
end
