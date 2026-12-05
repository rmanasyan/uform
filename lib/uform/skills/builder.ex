defmodule Uform.Skills.Builder do
  @moduledoc """
  Reads the catalog data files and validates them. Used at compile time by
  `Uform.Skills.Catalog`; this is the only place that does file IO.
  """

  alias Uform.Planning.Target
  alias Uform.Skills.{Affinity, GoalTemplate, Prerequisite, Skill}

  @special_slugs %{
    "C#" => "csharp",
    "C++" => "cpp",
    ".NET" => "dotnet",
    ".NET Core" => "dotnet-core"
  }

  @doc "Turns a skill name into its slug key."
  @spec slug(String.t()) :: String.t()
  def slug(name) when is_binary(name) do
    case @special_slugs do
      %{^name => slug} ->
        slug

      _ ->
        name
        |> String.downcase()
        |> String.replace(".", "")
        |> String.replace(~r/[^a-z0-9]+/, "-")
        |> String.trim("-")
    end
  end

  @doc """
  Builds the catalog fields from the data files in `dir`.

  Raises `ArgumentError` if any key reference is unknown.
  """
  # Evaluates our own repo-controlled data files at compile time; no user input reaches it.
  # sobelow_skip ["RCE.CodeModule", "Traversal.FileModule"]
  @spec build(Path.t()) :: map()
  def build(dir) do
    kit = dir |> Path.join("skills.json") |> File.read!() |> Jason.decode!()
    {extensions, _} = dir |> Path.join("extensions.exs") |> Code.eval_file()
    {complexity, _} = dir |> Path.join("complexity.exs") |> Code.eval_file()
    {prerequisites, _} = dir |> Path.join("prerequisites.exs") |> Code.eval_file()
    {affinities, _} = dir |> Path.join("affinities.exs") |> Code.eval_file()
    {goals, _} = dir |> Path.join("goals.exs") |> Code.eval_file()

    data = %{
      skills: build_skills(kit, extensions, complexity),
      prerequisites: Enum.map(prerequisites, &prerequisite/1),
      affinities: Enum.map(affinities, &affinity/1),
      goal_templates: Enum.map(goals, &goal_template/1)
    }

    validate!(data)
    data
  end

  defp build_skills(kit, extensions, complexity) do
    names = Map.new(kit, &{&1["id"], &1["name"]})

    kit_skills =
      for %{"id" => id, "name" => name} = entry <- kit do
        key = slug(name)

        %Skill{
          key: key,
          name: name,
          category: entry["parent_id"] && slug(Map.fetch!(names, entry["parent_id"])),
          complexity: Map.get(complexity, key, 1.0) * 1.0,
          origin: :kit,
          kit_id: id
        }
      end

    added =
      for %{key: key, name: name} = ext <- extensions do
        %Skill{
          key: key,
          name: name,
          category: ext.category,
          complexity: ext.complexity * 1.0,
          origin: :added
        }
      end

    all = kit_skills ++ added
    skills = Map.new(all, &{&1.key, &1})

    if map_size(skills) != length(all) do
      dups = (Enum.map(all, & &1.key) -- Map.keys(skills)) |> Enum.uniq()
      raise ArgumentError, "duplicate skill keys in catalog: #{inspect(dups)}"
    end

    skills
  end

  defp prerequisite({skill, requires, min_level}),
    do: %Prerequisite{skill: skill, requires: requires, min_level: min_level}

  defp affinity({from, to, factor, note}),
    do: %Affinity{from: from, to: to, factor: factor, note: note}

  defp goal_template(%{key: key, kind: kind, title: title, targets: targets}) do
    %GoalTemplate{
      key: key,
      kind: kind,
      title: title,
      targets:
        for {skill, level, importance} <- targets do
          %Target{key: skill, level: level, importance: importance, origin: :template}
        end
    }
  end

  defp validate!(data) do
    keys = data.skills

    check = fn key, where ->
      unless is_map_key(keys, key),
        do: raise(ArgumentError, "unknown skill key #{inspect(key)} in #{where}")
    end

    for {_, s} <- data.skills, s.category != nil do
      check.(s.category, "category of #{s.key}")
    end

    for p <- data.prerequisites do
      check.(p.skill, "prerequisites")
      check.(p.requires, "prerequisites")
    end

    for a <- data.affinities do
      check.(a.from, "affinities")
      check.(a.to, "affinities")

      if a.factor <= 0 or a.factor > 0.6,
        do: raise(ArgumentError, "affinity factor out of (0, 0.6]: #{inspect(a)}")
    end

    for g <- data.goal_templates, t <- g.targets, do: check.(t.key, "goal #{g.key}")

    :ok
  end
end
