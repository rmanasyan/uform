defmodule Uform.Skills.Graph do
  @moduledoc """
  A pure lookup graph over the skill catalog: skills by key, hard prerequisite
  edges (`requires`) and soft transfer edges (`affinities`, indexed by target).
  """

  alias Uform.Skills.{Affinity, Catalog, Prerequisite, Skill}

  @enforce_keys [:skills, :requires, :affinities]
  defstruct [:skills, :requires, :affinities]

  @type key :: String.t()
  @type t :: %__MODULE__{
          skills: %{key() => Skill.t()},
          requires: %{key() => [{key(), 1..4}]},
          affinities: %{key() => [Affinity.t()]}
        }

  @doc "Builds the graph from a catalog."
  @spec new(Catalog.t()) :: t()
  def new(%Catalog{} = catalog) do
    from_parts(Map.values(catalog.skills), catalog.prerequisites, catalog.affinities)
  end

  @doc "Builds the graph from raw skills, prerequisites and affinities."
  @spec from_parts([Skill.t()], [Prerequisite.t()], [Affinity.t()]) :: t()
  def from_parts(skills, prerequisites, affinities) do
    %__MODULE__{
      skills: Map.new(skills, &{&1.key, &1}),
      requires:
        Enum.group_by(prerequisites, & &1.skill, &{&1.requires, &1.min_level})
        |> Map.new(fn {key, edges} -> {key, Enum.reverse(edges)} end),
      affinities: Enum.group_by(affinities, & &1.to)
    }
  end

  @doc "Looks up a skill by key."
  @spec skill(t(), key()) :: {:ok, Skill.t()} | :error
  def skill(%__MODULE__{skills: skills}, key), do: Map.fetch(skills, key)

  @doc """
  Direct prerequisites of `key` as `{required_key, min_level}`, in catalog order;
  `[]` when none.
  """
  @spec requires(t(), key()) :: [{key(), 1..4}]
  def requires(%__MODULE__{requires: requires}, key), do: Map.get(requires, key, [])

  @doc "Affinities that transfer into `key`; `[]` when none."
  @spec affinities_to(t(), key()) :: [Affinity.t()]
  def affinities_to(%__MODULE__{affinities: affinities}, key), do: Map.get(affinities, key, [])

  @doc "True when the prerequisite edges contain no cycle (Kahn's algorithm)."
  @spec acyclic?(t()) :: boolean()
  def acyclic?(%__MODULE__{requires: requires}) do
    # Nodes come from `requires` alone: only prerequisite edges can form cycles.
    nodes =
      requires
      |> Enum.flat_map(fn {key, edges} -> [key | Enum.map(edges, &elem(&1, 0))] end)
      |> Enum.uniq()

    deps = Map.new(requires, fn {key, edges} -> {key, MapSet.new(edges, &elem(&1, 0))} end)
    reduce(nodes, deps, 0) == length(nodes)
  end

  # Repeatedly removes nodes with no remaining dependencies; returns how many were removed.
  defp reduce(nodes, deps, removed) do
    {ready, rest} = Enum.split_with(nodes, &(MapSet.size(Map.get(deps, &1, MapSet.new())) == 0))

    case ready do
      [] ->
        removed

      _ ->
        done = MapSet.new(ready)
        deps = Map.new(deps, fn {key, ds} -> {key, MapSet.difference(ds, done)} end)
        reduce(rest, deps, removed + length(ready))
    end
  end
end
