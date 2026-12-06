defmodule Uform.Skills.Pack do
  @moduledoc """
  A skill map for a field outside the catalog: a topic, a goal title and kind,
  and up to 15 skills (`Uform.Skills.Pack.Skill` rows), drafted by the AI or
  built by hand, which the learner reviews before it becomes their goal.

  `changeset/2` checks what a draft can get wrong: the size, duplicate names,
  hours outside a level's range and prerequisite loops. `to_graph/1` and
  `targets/1` then feed the same planner as the catalog does. A row's hours
  become its complexity (`complexity/2`), so the estimator gives back about
  the hours the row asked for.

  Pure: no Repo, no IO.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Planning.Target
  alias Uform.Skills.{Catalog, Graph, Prerequisite}
  alias Uform.Skills.Pack.Skill

  @kinds [:role, :project, :stack]
  @max_skills 15
  @max_title 120
  @max_name 60
  @min_complexity 0.3
  @max_complexity 1.6

  # The estimator's band hours (2, 8, 20, 40) summed from zero to each level:
  # the hours that reaching the level takes at complexity 1.0.
  @level_hours %{1 => 2, 2 => 10, 3 => 30, 4 => 70}
  # The whole hours whose complexity falls within 0.3..1.6 at each level.
  @hours_ranges %{1 => 1..3, 2 => 3..16, 3 => 9..48, 4 => 21..112}
  # `UformWeb.Format.level_name/1`'s words; the core can't call the web layer.
  @level_names %{1 => "aware", 2 => "working", 3 => "proficient", 4 => "expert"}

  @primary_key false
  embedded_schema do
    field :topic, :string
    field :title, :string
    field :kind, Ecto.Enum, values: @kinds, default: :project
    embeds_many :skills, Skill, on_replace: :delete
  end

  @type t :: %__MODULE__{
          topic: String.t() | nil,
          title: String.t() | nil,
          kind: :role | :project | :stack,
          skills: [Skill.t()]
        }

  @doc "The most skills a pack holds."
  @spec max_skills() :: pos_integer()
  def max_skills, do: @max_skills

  @doc """
  Casts and checks a pack. `skills` rows cast with `sort_param: :skills_sort`
  and `drop_param: :skills_drop`.

    * The title is required; the title and topic hold at most 120 characters.
    * A pack holds between 1 and 15 skills.
    * A row's name is required, at most 60 characters and unique by
      `Uform.Skills.Catalog.slug/1`: the later of two rows that slug alike gets
      "<earlier name> is already in this map. Rename or remove one." Its level
      is 1..4 and its hours sit inside `hours_range/1`; hours outside it say
      the level's range and the nearest level whose range holds them.
    * A row without an id, or whose id an earlier row holds, gets a fresh
      `"row-<n>"` above the pack's highest such number.
    * `requires` ids that name no row are dropped, so dropping a row through
      `skills_drop` also takes it out of the other rows' `requires`.
    * A prerequisite loop, a row requiring itself included, adds an error on
      `:skills` naming the loop's skills in the `names` option.

  The checks run over every row, also when `attrs` holds no skills, so
  `changeset(pack, %{})` re-checks a built pack. Every message is a sentence
  that says what to fix, since the learner reads it under the row.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(%__MODULE__{} = pack, attrs) do
    pack
    |> cast(attrs, [:topic, :title, :kind])
    |> validate_required(:title, message: "Give the map a title.")
    |> validate_required(:kind)
    |> validate_length(:topic,
      max: @max_title,
      message: "Keep the field to %{count} characters or fewer."
    )
    |> validate_length(:title,
      max: @max_title,
      message: "Keep the title to %{count} characters or fewer."
    )
    |> cast_embed(:skills,
      with: &skill_changeset/2,
      sort_param: :skills_sort,
      drop_param: :skills_drop
    )
    |> check_rows()
  end

  defp skill_changeset(skill, attrs) do
    skill
    |> cast(attrs, [:id, :name, :level, :hours, :requires, :origin], message: &cast_message/2)
    |> update_change(:name, &String.trim/1)
    |> validate_required(:name, message: "Name the skill.")
    |> validate_required(:level, message: "Pick a level.")
    |> validate_required(:hours, message: "Enter the hours a beginner needs.")
    |> validate_length(:name,
      max: @max_name,
      message: "Keep the name to %{count} characters or fewer."
    )
    |> validate_change(:name, fn :name, name ->
      if Catalog.slug(name) == "", do: [name: "Use letters or digits in the name."], else: []
    end)
    |> validate_number(:level,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 4,
      message: "Pick a level."
    )
    |> validate_hours()
  end

  defp cast_message(:hours, _meta), do: "Enter whole hours, like 8."
  defp cast_message(:level, _meta), do: "Pick a level."
  defp cast_message(_field, _meta), do: "is invalid"

  defp validate_hours(changeset) do
    level = get_field(changeset, :level)
    hours = get_field(changeset, :hours)

    if is_integer(hours) and level in 1..4 and hours not in hours_range(level) do
      add_error(changeset, :hours, hours_message(level, hours), validation: :hours_range)
    else
      changeset
    end
  end

  # "Working takes 3–16 h. Enter hours in that range, or pick proficient
  # (9–48 h)." The level offered is the nearest whose range holds the hours.
  defp hours_message(level, hours) do
    fits =
      1..4
      |> Enum.filter(&(hours in hours_range(&1)))
      |> Enum.min_by(&abs(&1 - level), fn -> nil end)

    or_pick = if fits, do: ", or pick #{@level_names[fits]} (#{range_text(fits)})", else: ""

    "#{String.capitalize(@level_names[level])} takes #{range_text(level)}. " <>
      "Enter hours in that range#{or_pick}."
  end

  defp range_text(level) do
    first..last//_ = hours_range(level)
    "#{first}–#{last} h"
  end

  defp check_rows(changeset) do
    rows = changeset |> rows() |> put_ids() |> drop_unknown_requires() |> mark_duplicates()

    changeset
    |> put_embed(:skills, rows)
    |> validate_size_and_loops(rows)
  end

  # The kept rows' changesets. Without a :skills change (no skills in attrs),
  # the pack's own rows, cast again so every row check runs.
  defp rows(changeset) do
    case fetch_change(changeset, :skills) do
      {:ok, rows} ->
        Enum.reject(rows, &(&1.action in [:replace, :delete]))

      :error ->
        changeset
        |> get_field(:skills)
        |> Enum.map(&skill_changeset(%Skill{}, Map.from_struct(&1)))
    end
  end

  defp put_ids(rows) do
    highest =
      rows
      |> Enum.map(&(&1 |> get_field(:id) |> row_number()))
      |> Enum.max(fn -> 0 end)

    {rows, _} =
      Enum.map_reduce(rows, {MapSet.new(), highest}, fn row, {taken, highest} ->
        id = get_field(row, :id)

        if is_binary(id) and not MapSet.member?(taken, id) do
          {row, {MapSet.put(taken, id), highest}}
        else
          fresh = "row-#{highest + 1}"
          {put_change(row, :id, fresh), {MapSet.put(taken, fresh), highest + 1}}
        end
      end)

    rows
  end

  defp row_number("row-" <> n) do
    case Integer.parse(n) do
      {n, ""} when n > 0 -> n
      _ -> 0
    end
  end

  defp row_number(_id), do: 0

  defp drop_unknown_requires(rows) do
    ids = MapSet.new(rows, &get_field(&1, :id))

    Enum.map(rows, fn row ->
      requires = (get_field(row, :requires) || []) |> Enum.filter(&(&1 in ids)) |> Enum.uniq()
      put_change(row, :requires, requires)
    end)
  end

  defp mark_duplicates(rows) do
    {rows, _seen} = Enum.map_reduce(rows, %{}, &mark_duplicate/2)
    rows
  end

  # `seen` maps each slug to the name of the first row that has it. The
  # name goes in a binding, so a name like "%{count}" stays text.
  defp mark_duplicate(row, seen) do
    name = get_field(row, :name)
    slug = slug(name)

    case seen do
      _ when slug == "" ->
        {row, seen}

      %{^slug => first} ->
        message = "%{name} is already in this map. Rename or remove one."
        {add_error(row, :name, message, name: first, validation: :unique), seen}

      _ ->
        {row, Map.put(seen, slug, name)}
    end
  end

  defp slug(name) when is_binary(name), do: Catalog.slug(name)
  defp slug(_name), do: ""

  # Loops are only looked for in a pack of an allowed size: finding one costs
  # more than linear time, and an oversized pack is invalid anyway.
  defp validate_size_and_loops(changeset, []) do
    add_error(changeset, :skills, "Add at least one skill.", validation: :length, kind: :min)
  end

  defp validate_size_and_loops(changeset, rows) when length(rows) > @max_skills do
    add_error(changeset, :skills, "Keep the map to %{count} skills or fewer.",
      count: @max_skills,
      validation: :length,
      kind: :max
    )
  end

  defp validate_size_and_loops(changeset, rows) do
    case loop(rows) do
      [] ->
        changeset

      ids ->
        names = Map.new(rows, &{get_field(&1, :id), get_field(&1, :name)})

        add_error(
          changeset,
          :skills,
          "These skills build on each other in a loop: %{names}. Remove one of them.",
          names: Enum.map_join(ids, ", ", &(names[&1] || &1)),
          validation: :acyclic
        )
    end
  end

  # The ids of one prerequisite loop, in loop order from its earliest row, or
  # [] when there is none. Kahn's algorithm releases every row whose
  # prerequisites are all released; each row it can't release still requires
  # another such row, so following first requirements from one of them comes
  # back round to a row already on the path.
  defp loop(rows) do
    requires = Enum.map(rows, &{get_field(&1, :id), get_field(&1, :requires)})

    case unreleased(requires) do
      [] ->
        []

      [{id, _} | _] = stuck ->
        loop = walk(stuck, id, [])
        order = rows |> Enum.map(&get_field(&1, :id)) |> Enum.with_index() |> Map.new()
        start = loop |> Enum.with_index() |> Enum.min_by(fn {id, _} -> order[id] end) |> elem(1)
        {before, rest} = Enum.split(loop, start)
        rest ++ before
    end
  end

  defp unreleased(requires) do
    case Enum.split_with(requires, fn {_id, ids} -> ids == [] end) do
      {[], stuck} ->
        stuck

      {released, rest} ->
        done = MapSet.new(released, &elem(&1, 0))

        rest
        |> Enum.map(fn {id, ids} -> {id, Enum.reject(ids, &(&1 in done))} end)
        |> unreleased()
    end
  end

  defp walk(stuck, id, path) do
    if id in path do
      path |> Enum.reverse() |> Enum.drop_while(&(&1 != id))
    else
      {^id, [next | _]} = List.keyfind(stuck, id, 0)
      walk(stuck, next, [id | path])
    end
  end

  @doc """
  The whole hours a skill can take to reach `level` from zero: those whose
  complexity (`complexity/2`) falls within 0.3..1.6.

      iex> Uform.Skills.Pack.hours_range(2)
      3..16
  """
  @spec hours_range(1..4) :: Range.t()
  def hours_range(level), do: Map.fetch!(@hours_ranges, level)

  @doc """
  The complexity that makes the estimator give `hours` for reaching `level`
  from zero: `hours` over the level's band hours (2, 10, 30 or 70), clamped
  to 0.3..1.6 and rounded to 4 places, so whole hours plan back to the
  minute (2 places turned 20 h at proficient into 20.1 h).

      iex> Uform.Skills.Pack.complexity(10, 2)
      1.0
      iex> Uform.Skills.Pack.complexity(20, 3)
      0.6667
      iex> Uform.Skills.Pack.complexity(100, 2)
      1.6
  """
  @spec complexity(number(), 1..4) :: float()
  def complexity(hours, level) do
    (hours / Map.fetch!(@level_hours, level))
    |> max(@min_complexity)
    |> min(@max_complexity)
    |> Float.round(4)
  end

  @doc """
  The custom skill key for a row: `"u-"` and the slug of its name, as
  `Uform.Profiles.CustomSkill` keys it.

      iex> Uform.Skills.Pack.key(%Uform.Skills.Pack.Skill{name: "Buoyancy control"})
      "u-buoyancy-control"
  """
  @spec key(Skill.t()) :: String.t()
  def key(%Skill{name: name}), do: "u-" <> Catalog.slug(name)

  @doc """
  Whether `key` is a custom skill's: a skill map's (`key/1`) or one the
  learner added (`Uform.Profiles.CustomSkill`), both keyed `"u-…"`. No
  catalog key is, and nothing about a custom skill says software.

      iex> Uform.Skills.Pack.custom_key?("u-buoyancy-control")
      true
      iex> Uform.Skills.Pack.custom_key?("elixir")
      false
  """
  @spec custom_key?(String.t()) :: boolean()
  def custom_key?("u-" <> _), do: true
  def custom_key?(key) when is_binary(key), do: false

  @doc """
  A valid pack as a graph for the planner: each row a custom skill (no
  category, its origin, `complexity/2` of its hours) and each `requires` id
  an edge at the required row's own level. No affinities: nothing in the
  catalog transfers into a new field.
  """
  @spec to_graph(t()) :: Graph.t()
  def to_graph(%__MODULE__{skills: rows}) do
    by_id = Map.new(rows, &{&1.id, &1})

    skills =
      for row <- rows do
        %Uform.Skills.Skill{
          key: key(row),
          name: row.name,
          complexity: complexity(row.hours, row.level),
          origin: row.origin
        }
      end

    prerequisites =
      for row <- rows, {:ok, required} <- Enum.map(row.requires, &Map.fetch(by_id, &1)) do
        %Prerequisite{skill: key(row), requires: key(required), min_level: required.level}
      end

    Graph.from_parts(skills, prerequisites, [])
  end

  @doc """
  Every row as a core target at its level, with origin `:ai`, the learner's
  own rows included: a goal skill of origin `:ai` is never carried over as
  learner-added when the goal changes later.
  """
  @spec targets(t()) :: [Target.t()]
  def targets(%__MODULE__{skills: rows}) do
    for row <- rows, do: %Target{key: key(row), level: row.level, importance: :core, origin: :ai}
  end

  @doc "A pack titled after `topic` with one empty row, for building by hand."
  @spec blank(String.t()) :: t()
  def blank(topic), do: %__MODULE__{topic: topic, title: topic, skills: [%Skill{id: "row-1"}]}
end
