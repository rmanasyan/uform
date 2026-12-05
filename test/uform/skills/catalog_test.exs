defmodule Uform.Skills.CatalogTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.Target
  alias Uform.Skills.{Catalog, GoalTemplate}

  doctest Uform.Skills.Catalog

  setup_all do
    {:ok, catalog: Catalog.dev()}
  end

  test "includes all 100 kit skills with unique slugs", %{catalog: catalog} do
    kit = catalog.skills |> Map.values() |> Enum.filter(&(&1.origin == :kit))

    assert length(kit) == 100
    assert kit |> Enum.map(& &1.kit_id) |> Enum.uniq() |> length() == 100
    assert map_size(catalog.skills) == length(Enum.uniq(Map.keys(catalog.skills)))
    assert Enum.all?(catalog.skills, fn {key, skill} -> key == skill.key end)
  end

  test "slug handles special names" do
    assert Catalog.slug("C#") == "csharp"
    assert Catalog.slug("C++") == "cpp"
    assert Catalog.slug(".NET") == "dotnet"
    assert Catalog.slug(".NET Core") == "dotnet-core"
    assert Catalog.slug("React.js") == "reactjs"
    assert Catalog.slug("REST API") == "rest-api"
  end

  test "kit categories come from parent_id", %{catalog: catalog} do
    assert catalog.skills["reactjs"].category == "javascript"
    assert catalog.skills["dotnet-core"].category == "dotnet"
    assert catalog.skills["javascript"].category == nil
  end

  test "extension skills are marked as added", %{catalog: catalog} do
    for key <- ~w(elixir phoenix liveview ecto otp exunit rust cargo tokio functional-programming) do
      assert %{origin: :added, kit_id: nil} = catalog.skills[key]
    end

    assert catalog.skills["elixir"].complexity == 1.1
    assert catalog.skills["liveview"].name == "Phoenix LiveView"
    assert catalog.skills["phoenix"].category == "elixir"
    assert catalog.skills["tokio"].category == "rust"
    assert catalog.skills["git"].complexity == 0.6
    assert catalog.skills["sql"].complexity == 1.0
  end

  test "every reference resolves", %{catalog: catalog} do
    keys = Map.keys(catalog.skills)

    for p <- catalog.prerequisites do
      assert p.skill in keys and p.requires in keys, inspect(p)
      assert p.min_level in 1..4
    end

    for a <- catalog.affinities do
      assert a.from in keys and a.to in keys, inspect(a)
      assert a.note != ""
    end

    for g <- catalog.goal_templates, t <- g.targets do
      assert t.key in keys, "#{g.key}: #{t.key}"
    end

    for {_, s} <- catalog.skills, s.category != nil do
      assert s.category in keys
    end
  end

  test "affinity factors are in (0, 0.6]", %{catalog: catalog} do
    assert catalog.affinities != []
    assert Enum.all?(catalog.affinities, &(&1.factor > 0 and &1.factor <= 0.6))
  end

  test "goal targets use levels 1..4", %{catalog: catalog} do
    assert length(catalog.goal_templates) >= 18

    for g <- catalog.goal_templates, t <- g.targets do
      assert t.level in 1..4
      assert t.importance in [:core, :recommended]
      assert t.origin == :template
    end
  end

  test "elixir-backend-developer template has the PRD targets", %{catalog: catalog} do
    assert {:ok, %GoalTemplate{kind: :role, targets: targets}} =
             Catalog.goal_template(catalog, "elixir-backend-developer")

    summary = for %Target{key: k, level: l, importance: i} <- targets, do: {k, l, i}

    assert Enum.sort(summary) ==
             Enum.sort([
               {"elixir", 3, :core},
               {"phoenix", 3, :core},
               {"ecto", 3, :core},
               {"otp", 2, :core},
               {"exunit", 2, :core},
               {"postgresql", 3, :core},
               {"rest-api", 3, :core},
               {"git", 3, :core},
               {"liveview", 2, :recommended},
               {"docker", 2, :recommended},
               {"linux", 2, :recommended},
               {"github-actions", 2, :recommended}
             ])

    assert Catalog.goal_template(catalog, "nope") == :error
  end

  test "required prerequisites and affinities are present", %{catalog: catalog} do
    prereqs = for p <- catalog.prerequisites, do: {p.skill, p.requires, p.min_level}

    for edge <- [
          {"typescript", "javascript", 2},
          {"nextjs", "reactjs", 2},
          {"kubernetes", "docker", 2},
          {"postgresql", "sql", 2},
          {"phoenix", "elixir", 2},
          {"liveview", "phoenix", 2},
          {"ecto", "elixir", 2},
          {"ecto", "sql", 2},
          {"otp", "elixir", 2},
          {"exunit", "elixir", 1},
          {"elixir", "functional-programming", 1},
          {"tokio", "rust", 2}
        ] do
      assert edge in prereqs
    end

    affs = for a <- catalog.affinities, do: {a.from, a.to, a.factor}

    for edge <- [
          {"reactjs", "liveview", 0.35},
          {"jest", "exunit", 0.45},
          {"javascript", "functional-programming", 0.35},
          {"nextjs", "phoenix", 0.3},
          {"sql", "ecto", 0.3},
          {"typescript", "rust", 0.2}
        ] do
      assert edge in affs
    end
  end
end
