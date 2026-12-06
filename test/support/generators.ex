defmodule Uform.Generators do
  @moduledoc """
  StreamData generators for planning properties.
  """

  import StreamData

  alias Uform.Planning.Target
  alias Uform.Skills.{Affinity, Graph, Pack, Prerequisite, Skill}

  @doc """
  Generates `{graph, levels, targets}`: 1-25 acyclic skills `"s1"`, `"s2"`, ...
  (prerequisite edges only run from a higher index to a lower one), random
  affinities, levels 0-4, and 1-6 targets with levels 1-4. Complexities go
  down to 0.1 and affinities up to 1.0, so some gaps fall under the skip
  threshold, from the start or once an earlier step raises their source.
  """
  @spec dag_scenario() :: StreamData.t({Graph.t(), %{String.t() => 0..4}, [Target.t()]})
  def dag_scenario do
    bind(integer(1..25), fn n ->
      keys = for i <- 1..n, do: "s#{i}"

      tuple({
        skills(keys),
        prerequisites(n),
        affinities(keys),
        levels(keys),
        targets(keys)
      })
      |> map(fn {skills, prereqs, affs, levels, targets} ->
        {Graph.from_parts(skills, prereqs, affs), levels, targets}
      end)
    end)
  end

  @doc """
  Generates attrs for `Uform.Skills.Pack.changeset/2`: 1-15 rows with ids
  `"r1"`, `"r2"`, ... in shuffled order, unique names, levels 1-4, hours
  inside `Pack.hours_range/1`, and `requires` by row id. A row only requires
  rows with a lower index, so the map is acyclic.
  """
  @spec pack_scenario() :: StreamData.t(map())
  def pack_scenario do
    bind(integer(1..Pack.max_skills()), fn n ->
      tuple({pack_rows(n), pack_edges(n), member_of([:role, :project, :stack])})
      |> map(&pack_attrs/1)
    end)
  end

  defp pack_attrs({rows, edges, kind}) do
    skills =
      rows
      |> Enum.sort_by(fn {_row, order} -> order end)
      |> Enum.map(fn {row, _order} ->
        Map.put(row, :requires, for({hi, lo} <- edges, "r#{hi}" == row.id, do: "r#{lo}"))
      end)

    %{topic: "A new field", title: "A new field", kind: kind, skills: skills}
  end

  defp pack_rows(n) do
    1..n
    |> Enum.map(fn i ->
      bind(integer(1..4), fn level ->
        row =
          fixed_map(%{
            id: constant("r#{i}"),
            name: map(string(:alphanumeric, min_length: 1, max_length: 12), &"#{&1} #{i}"),
            level: constant(level),
            hours: integer(Pack.hours_range(level)),
            origin: member_of([:ai, :user])
          })

        tuple({row, integer()})
      end)
    end)
    |> fixed_list()
  end

  defp pack_edges(n) when n < 2, do: constant([])

  defp pack_edges(n) do
    bind(integer(2..n), fn hi -> tuple({constant(hi), integer(1..(hi - 1))}) end)
    |> list_of(max_length: 3 * n)
    |> map(&Enum.uniq/1)
  end

  defp skills(keys) do
    keys
    |> Enum.map(fn key ->
      map(float(min: 0.1, max: 1.5), &%Skill{key: key, name: "Skill " <> key, complexity: &1})
    end)
    |> fixed_list()
  end

  defp prerequisites(n) when n < 2, do: constant([])

  defp prerequisites(n) do
    edge =
      bind(integer(2..n), fn hi ->
        tuple({constant(hi), integer(1..(hi - 1)), integer(1..3)})
      end)

    edge
    |> list_of(max_length: 3 * n)
    |> map(fn edges ->
      edges
      |> Enum.uniq_by(fn {hi, lo, _} -> {hi, lo} end)
      |> Enum.map(fn {hi, lo, min} ->
        %Prerequisite{skill: "s#{hi}", requires: "s#{lo}", min_level: min}
      end)
    end)
  end

  defp affinities(keys) do
    pair = tuple({member_of(keys), member_of(keys), float(min: 0.1, max: 1.0)})

    pair
    |> list_of(max_length: 10)
    |> map(fn pairs ->
      pairs
      |> Enum.reject(fn {from, to, _} -> from == to end)
      |> Enum.uniq_by(fn {from, to, _} -> {from, to} end)
      |> Enum.map(fn {from, to, f} ->
        %Affinity{from: from, to: to, factor: f, note: "#{from} helps #{to}"}
      end)
    end)
  end

  defp levels(keys) do
    keys
    |> Enum.map(fn key -> map(integer(0..4), &{key, &1}) end)
    |> fixed_list()
    |> map(&Map.new/1)
  end

  defp targets(keys) do
    tuple({member_of(keys), integer(1..4), member_of([:core, :recommended])})
    |> list_of(min_length: 1, max_length: 6)
    |> map(fn ts ->
      ts
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.map(fn {key, level, imp} -> %Target{key: key, level: level, importance: imp} end)
    end)
  end
end
