defmodule Uform.Coach.DomainDraft do
  @moduledoc """
  The model's draft of a skill map for a field outside the catalog: a title,
  a kind and up to 15 skills, each with a row id, a name, the level to reach,
  the beginner hours that takes, the ids it builds on and a short reason.

  There is no catalog to check the skills against, so `parse/2` clamps what
  can be clamped and then runs `Uform.Skills.Pack.changeset/2`, which rejects
  what can't be trusted, such as a prerequisite loop or a blank name, and
  backs up every clamp. The reason is asked for so the model weighs each
  skill, but a pack row has no place for it, so it isn't kept.

  Pure: no Repo, no IO.
  """

  import Ecto.Changeset, only: [add_error: 3, apply_action: 2, change: 1]

  alias Uform.Coach.{Schema, Text}
  alias Uform.Skills.{Catalog, Pack}

  @kinds ~w(role project stack)
  # The pack's own limits on a title and a skill name.
  @max_title 120
  @max_name 60

  @doc """
  The JSON schema the model's answer must fit. Properties go out in order
  (`Uform.Coach.Schema.object/1`): the map's title and kind before its skills,
  and each skill's id and name before its level, hours, prerequisites and
  reason. No field is named `key` or `from`, so the facade never reads a
  failed parse as off-catalog.
  """
  @spec json_schema() :: map()
  def json_schema do
    skill =
      Schema.object([
        {"id", %{"type" => "string"}},
        {"name", %{"type" => "string"}},
        {"level", %{"type" => "integer", "enum" => [1, 2, 3, 4]}},
        {"hours", %{"type" => "integer"}},
        {"requires", %{"type" => "array", "items" => %{"type" => "string"}}},
        {"why", %{"type" => "string"}}
      ])

    Schema.object([
      {"title", %{"type" => "string"}},
      {"kind", %{"type" => "string", "enum" => @kinds}},
      {"skills", %{"type" => "array", "items" => skill}}
    ])
  end

  @doc """
  Clamps the decoded answer into a pack about `topic`, then checks it with
  `Uform.Skills.Pack.changeset/2`. The clamps, in order:

    * names are cut to 60 characters, and of skills whose names then slug
      alike (`Uform.Skills.Catalog.slug/1`) only the first is kept;
    * the first 15 skills are kept;
    * ids are slugged (`Uform.Skills.Catalog.slug/1`); a blank or repeated one
      is left for the changeset to replace with a fresh `"row-<n>"`;
    * levels are clamped to 1..4, and hours rounded and clamped into the
      level's `Uform.Skills.Pack.hours_range/1`;
    * `requires` ids are slugged the same way, and those naming the skill
      itself or no kept skill are dropped;
    * the title is cut to 120 characters, falling back to `topic` when
      blank, and a missing or unknown kind is `"project"`;
    * every skill gets origin `:ai`.

  A loop that remains, such as two skills requiring each other, is an
  `{:error, changeset}`.
  """
  @spec parse(term(), String.t()) :: {:ok, Pack.t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json, topic) when is_binary(topic) do
    %Pack{}
    |> Pack.changeset(clamp(json, topic))
    |> apply_action(:validate)
  end

  def parse(_other, topic) when is_binary(topic) do
    {:error, %Pack{topic: topic} |> change() |> add_error(:base, "is not an object")}
  end

  defp clamp(json, topic) do
    %{
      "topic" => topic,
      "title" => title(json["title"], topic),
      "kind" => kind(json["kind"]),
      "skills" => skills(json["skills"])
    }
  end

  defp title(title, topic) do
    case text(title) do
      "" -> topic
      title -> Text.clamp(title, @max_title)
    end
  end

  defp kind(kind) when kind in @kinds, do: kind
  defp kind(_other), do: "project"

  defp skills(list) when is_list(list) do
    rows =
      list
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Map.put(&1, "name", name(&1["name"])))
      |> uniq_names()
      |> Enum.take(Pack.max_skills())
      |> slug_ids()

    ids = for %{"id" => id} <- rows, id != nil, into: MapSet.new(), do: id

    Enum.map(rows, fn row ->
      level = level(row["level"])

      %{
        "id" => row["id"],
        "name" => row["name"],
        "level" => level,
        "hours" => hours(row["hours"], level),
        "requires" => requires(row["requires"], row["id"], ids),
        "origin" => "ai"
      }
    end)
  end

  defp skills(_other), do: []

  # Of rows whose cut names slug alike, the first stays. The others'
  # requirements on a dropped row's id are then dropped as unknown, unless a
  # kept row holds the same id. A name with no slug is left for the changeset
  # to reject.
  defp uniq_names(rows) do
    {rows, _seen} =
      Enum.flat_map_reduce(rows, MapSet.new(), fn row, seen ->
        slug = slug(row["name"])

        cond do
          slug == "" -> {[row], seen}
          MapSet.member?(seen, slug) -> {[], seen}
          true -> {[row], MapSet.put(seen, slug)}
        end
      end)

    rows
  end

  # A blank or repeated id becomes nil, which the changeset replaces.
  defp slug_ids(rows) do
    {rows, _taken} =
      Enum.map_reduce(rows, MapSet.new(), fn row, taken ->
        id = slug(row["id"])

        if id == "" or MapSet.member?(taken, id),
          do: {Map.put(row, "id", nil), taken},
          else: {Map.put(row, "id", id), MapSet.put(taken, id)}
      end)

    rows
  end

  defp requires(list, own, ids) when is_list(list) do
    list
    |> Enum.map(&slug/1)
    |> Enum.filter(&(&1 != own and MapSet.member?(ids, &1)))
    |> Enum.uniq()
  end

  defp requires(_other, _own, _ids), do: []

  defp level(level) when is_integer(level), do: level |> max(1) |> min(4)
  defp level(level), do: level

  defp hours(hours, level) when is_number(hours) and level in 1..4 do
    first..last//_ = Pack.hours_range(level)
    hours |> round() |> max(first) |> min(last)
  end

  defp hours(hours, _level), do: hours

  defp name(name) when is_binary(name), do: name |> String.trim() |> Text.clamp(@max_name)
  defp name(name), do: name

  defp slug(value) when is_binary(value), do: Catalog.slug(value)
  defp slug(_value), do: ""

  defp text(value) when is_binary(value), do: String.trim(value)
  defp text(_value), do: ""
end
