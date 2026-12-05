defmodule Uform.Skills.Builder do
  @moduledoc """
  Reads and validates the catalog data files. It does file IO, so it is only
  invoked at compile time by `Uform.Skills.Catalog`, never at runtime.
  """

  alias Uform.Planning.Target
  alias Uform.Skills.{Affinity, GoalTemplate, Prerequisite, Skill}

  @kinds [:role, :project, :stack]
  @importances [:core, :recommended]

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

  Raises `ArgumentError` naming the offending value if a file is malformed or
  any key reference, level, kind, importance, complexity or factor is invalid.
  """
  # Evaluates our own repo-controlled data files at compile time; no user input reaches it.
  # sobelow_skip ["RCE.CodeModule", "Traversal.FileModule"]
  @spec build(Path.t()) :: %{
          skills: %{String.t() => Skill.t()},
          prerequisites: [Prerequisite.t()],
          affinities: [Affinity.t()],
          goal_templates: [GoalTemplate.t()]
        }
  def build(dir) do
    kit = dir |> Path.join("skills.json") |> File.read!() |> Jason.decode!()
    {extensions, _} = dir |> Path.join("extensions.exs") |> Code.eval_file()
    {complexity, _} = dir |> Path.join("complexity.exs") |> Code.eval_file()
    {prerequisites, _} = dir |> Path.join("prerequisites.exs") |> Code.eval_file()
    {affinities, _} = dir |> Path.join("affinities.exs") |> Code.eval_file()
    {goals, _} = dir |> Path.join("goals.exs") |> Code.eval_file()

    skills = build_skills(kit, extensions, complexity)

    data = %{
      skills: skills,
      prerequisites: Enum.map(prerequisites, &prerequisite/1),
      affinities: Enum.map(affinities, &affinity/1),
      goal_templates: Enum.map(goals, &goal_template/1)
    }

    validate!(data)
    data
  end

  @extension_fields [:key, :name, :category, :complexity]

  defp build_skills(kit, extensions, complexity) do
    kit = Enum.map(kit, &kit_entry/1)
    names = Map.new(kit, &{&1.id, &1.name})
    kit_keys = MapSet.new(kit, &slug(&1.name))

    case Enum.reject(Map.keys(complexity), &MapSet.member?(kit_keys, &1)) do
      [] -> :ok
      [key | _] -> raise ArgumentError, "unknown skill key #{inspect(key)} in complexity.exs"
    end

    all =
      Enum.map(kit, &kit_skill(&1, names, complexity)) ++ Enum.map(extensions, &extension_skill/1)

    skills = Map.new(all, &{&1.key, &1})

    if map_size(skills) != length(all) do
      dups = (Enum.map(all, & &1.key) -- Map.keys(skills)) |> Enum.uniq()
      raise ArgumentError, "duplicate skill keys in catalog: #{inspect(dups)}"
    end

    skills
  end

  defp kit_entry(%{"id" => id, "name" => name} = entry) when is_integer(id) and is_binary(name),
    do: %{id: id, name: name, parent_id: entry["parent_id"]}

  defp kit_entry(entry) do
    raise ArgumentError,
          ~s|kit entry #{inspect(entry)} in skills.json needs an integer "id" and a string "name"|
  end

  defp kit_skill(%{id: id, name: name, parent_id: parent_id}, names, complexity) do
    key = slug(name)

    %Skill{
      key: key,
      name: name,
      category: kit_category(parent_id, names, name),
      complexity: check_complexity!(Map.get(complexity, key, 1.0), key),
      origin: :kit,
      kit_id: id
    }
  end

  defp kit_category(nil, _names, _name), do: nil

  defp kit_category(parent_id, names, name) do
    case names do
      %{^parent_id => parent} ->
        slug(parent)

      _ ->
        raise ArgumentError,
              "kit entry #{inspect(name)} has unknown parent_id #{inspect(parent_id)} in skills.json"
    end
  end

  defp extension_skill(%{} = ext) do
    case Enum.reject(@extension_fields, &is_map_key(ext, &1)) do
      [] ->
        %Skill{
          key: ext.key,
          name: ext.name,
          category: ext.category,
          complexity: check_complexity!(ext.complexity, ext.key),
          origin: :added
        }

      [field | _] ->
        raise ArgumentError,
              "extension #{inspect(ext)} is missing required field #{inspect(field)}"
    end
  end

  defp extension_skill(ext),
    do: raise(ArgumentError, "extension #{inspect(ext)} in extensions.exs must be a map")

  defp check_complexity!(value, _key) when is_float(value) and value >= 0.3 and value <= 1.6,
    do: value

  defp check_complexity!(value, key),
    do:
      raise(
        ArgumentError,
        "complexity #{inspect(value)} for #{inspect(key)} must be a float in 0.3..1.6"
      )

  defp prerequisite({skill, requires, min_level}),
    do: %Prerequisite{skill: skill, requires: requires, min_level: min_level}

  defp prerequisite(entry) do
    raise ArgumentError,
          "prerequisite #{inspect(entry)} in prerequisites.exs must be {skill, requires, min_level}"
  end

  defp affinity({from, to, factor, note}),
    do: %Affinity{from: from, to: to, factor: factor, note: note}

  defp affinity(entry) do
    raise ArgumentError,
          "affinity #{inspect(entry)} in affinities.exs must be {from, to, factor, note}"
  end

  defp goal_template(%{key: key, kind: kind, title: title, targets: targets})
       when is_list(targets) do
    %GoalTemplate{
      key: key,
      kind: kind,
      title: title,
      targets: Enum.map(targets, &target(&1, key))
    }
  end

  defp goal_template(entry) do
    raise ArgumentError,
          "goal #{inspect(entry)} in goals.exs needs :key, :kind, :title and a :targets list"
  end

  defp target({skill, level, importance}, _goal_key),
    do: %Target{key: skill, level: level, importance: importance, origin: :template}

  defp target(entry, goal_key) do
    raise ArgumentError,
          "goal #{inspect(goal_key)} target #{inspect(entry)} must be {key, level, importance}"
  end

  defp validate!(%{skills: skills} = data) do
    skills
    |> Map.values()
    |> Enum.filter(& &1.category)
    |> Enum.each(&check_key!(skills, &1.category, "category of #{inspect(&1.key)}"))

    Enum.each(data.prerequisites, &validate_prerequisite!(&1, skills))
    Enum.each(data.affinities, &validate_affinity!(&1, skills))
    Enum.each(data.goal_templates, &validate_goal!(&1, skills))
  end

  defp validate_prerequisite!(p, skills) do
    where = "prerequisite #{inspect(p.skill)} -> #{inspect(p.requires)}"
    check_key!(skills, p.skill, where)
    check_key!(skills, p.requires, where)
    check_level!(p.min_level, where)

    if p.skill == p.requires,
      do: raise(ArgumentError, "#{where}: a skill cannot require itself")
  end

  defp validate_affinity!(a, skills) do
    where = "affinity #{inspect(a.from)} -> #{inspect(a.to)}"
    check_key!(skills, a.from, where)
    check_key!(skills, a.to, where)

    if not (is_float(a.factor) and a.factor > 0 and a.factor <= 0.6),
      do: raise(ArgumentError, "#{where}: factor #{inspect(a.factor)} is not in (0, 0.6]")
  end

  defp validate_goal!(g, skills) do
    if g.kind not in @kinds,
      do: raise(ArgumentError, "goal #{inspect(g.key)}: kind #{inspect(g.kind)} is invalid")

    Enum.each(g.targets, &validate_target!(&1, g.key, skills))
  end

  defp validate_target!(t, goal_key, skills) do
    where = "goal #{inspect(goal_key)} target #{inspect(t.key)}"
    check_key!(skills, t.key, where)
    check_level!(t.level, where)

    if t.importance not in @importances,
      do: raise(ArgumentError, "#{where}: importance #{inspect(t.importance)} is invalid")
  end

  defp check_key!(skills, key, where) do
    if not is_map_key(skills, key),
      do: raise(ArgumentError, "unknown skill key #{inspect(key)} in #{where}")
  end

  defp check_level!(level, where) do
    if level not in 1..4,
      do: raise(ArgumentError, "#{where}: level #{inspect(level)} is not in 1..4")
  end
end
