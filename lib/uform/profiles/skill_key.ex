defmodule Uform.Profiles.SkillKey do
  @moduledoc """
  Shared changeset validation: a skill key must exist in the learner's graph
  (the catalog plus their custom skills).
  """

  import Ecto.Changeset

  alias Uform.Skills.Graph

  @doc "Adds an error on `field` unless its value is a skill key of `graph`."
  @spec validate(Ecto.Changeset.t(), atom(), Graph.t()) :: Ecto.Changeset.t()
  def validate(changeset, field, %Graph{} = graph) do
    validate_change(changeset, field, fn _, key ->
      case Graph.skill(graph, key) do
        {:ok, _} -> []
        :error -> [{field, "is not a known skill"}]
      end
    end)
  end
end
