defmodule Uform.Skills.Graph do
  @moduledoc """
  A pure lookup graph over the skill catalog: skills by key, hard prerequisite
  edges (`requires`) and soft transfer edges (`affinities`, indexed by target).

  Build it from the compiled catalog with `new/1`, then merge a learner's
  custom skills (origin `:user` or `:ai`, stored by the app outside the
  catalog) with `put_skills/4` before planning.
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

  @doc """
  Builds a graph from raw skills, prerequisites and affinities: the catalog,
  a pack of custom skills, or test data. Same merge rules as `put_skills/4`.
  """
  @spec from_parts([Skill.t()], [Prerequisite.t()], [Affinity.t()]) :: t()
  def from_parts(skills, prerequisites, affinities) do
    put_skills(
      %__MODULE__{skills: %{}, requires: %{}, affinities: %{}},
      skills,
      prerequisites,
      affinities
    )
  end

  @doc """
  Merges skills and their edges into `graph`, typically a learner's custom
  skills on top of the catalog graph.

  A skill replaces any skill with the same key. A prerequisite replaces the
  edge for the same `{skill, requires}` pair and an affinity the one for the
  same `{from, to}` pair, keeping its place; new edges go after existing ones.
  Merging the same parts twice therefore gives the same graph.

  Keys are not checked here, and custom edges can close a cycle: callers
  validate custom data against the graph and check `acyclic?/1` (the planner
  also returns `{:error, {:cycle, keys}}`).
  """
  @spec put_skills(t(), [Skill.t()], [Prerequisite.t()], [Affinity.t()]) :: t()
  def put_skills(%__MODULE__{} = graph, skills, prerequisites, affinities) do
    %__MODULE__{
      skills: Enum.reduce(skills, graph.skills, &Map.put(&2, &1.key, &1)),
      requires: Enum.reduce(prerequisites, graph.requires, &put_prerequisite/2),
      affinities: Enum.reduce(affinities, graph.affinities, &put_affinity/2)
    }
  end

  defp put_prerequisite(%Prerequisite{skill: skill, requires: required, min_level: min}, requires) do
    edge = {required, min}
    Map.update(requires, skill, [edge], &List.keystore(&1, required, 0, edge))
  end

  defp put_affinity(%Affinity{from: from, to: to} = affinity, affinities) do
    Map.update(affinities, to, [affinity], fn existing ->
      case Enum.find_index(existing, &(&1.from == from)) do
        nil -> existing ++ [affinity]
        index -> List.replace_at(existing, index, affinity)
      end
    end)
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
