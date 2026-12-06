defmodule Uform.Skills.PackTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Uform.DataCase, only: [errors_on: 1]

  alias Uform.Generators
  alias Uform.Planning
  alias Uform.Planning.{Availability, Outcome, Target}
  alias Uform.Skills.{Graph, Pack, Skill}

  doctest Pack

  @loop "These skills build on each other in a loop: %{names}. Remove one of them."

  defp row(id, name, attrs \\ %{}),
    do: Map.merge(%{"id" => id, "name" => name, "level" => 2, "hours" => 8}, attrs)

  defp changeset(rows),
    do: Pack.changeset(%Pack{}, %{"topic" => "Pottery", "title" => "Pottery", "skills" => rows})

  defp apply!(changeset), do: Ecto.Changeset.apply_action!(changeset, :validate)

  defp three_skills do
    [
      row("clay", "Clay prep", %{"level" => 1, "hours" => 2}),
      row("wheel", "Wheel throwing", %{"hours" => 8, "requires" => ["clay"]}),
      row("glaze", "Glazing", %{"level" => 3, "hours" => 20, "requires" => ["wheel"]})
    ]
  end

  defp plan_input(%Pack{} = pack) do
    %{
      graph: Pack.to_graph(pack),
      levels: %{},
      experience_years: 2,
      targets: Pack.targets(pack),
      availability: %Availability{weekly_minutes: 300, study_days: [1, 3, 5]},
      from: ~D[2026-12-07],
      excluded: MapSet.new()
    }
  end

  describe "changeset/2" do
    test "a three-skill map is valid and keeps its ids and edges" do
      changeset = changeset(three_skills())

      assert changeset.valid?
      pack = apply!(changeset)
      assert %Pack{topic: "Pottery", title: "Pottery", kind: :project} = pack
      assert Enum.map(pack.skills, & &1.id) == ["clay", "wheel", "glaze"]
      assert Enum.map(pack.skills, & &1.requires) == [[], ["clay"], ["wheel"]]
      assert Enum.all?(pack.skills, &(&1.origin == :user))
    end

    test "a map holds between one and fifteen skills" do
      rows = for i <- 1..16, do: row("r#{i}", "Skill #{i}")

      assert Pack.max_skills() == 15
      assert errors_on(changeset(rows)) == %{skills: ["Keep the map to 15 skills or fewer."]}
      assert changeset(Enum.take(rows, 15)).valid?
      assert errors_on(changeset([])) == %{skills: ["Add at least one skill."]}
    end

    test "a topic or title over 120 characters is invalid, and the title is required" do
      long = String.duplicate("a", 121)
      changeset = Pack.changeset(%Pack{}, %{topic: long, title: long, skills: three_skills()})

      assert %{topic: [_], title: [_]} = errors_on(changeset)

      assert %{title: ["Give the map a title."]} =
               errors_on(Pack.changeset(%Pack{}, %{title: " "}))
    end

    test "a name that slugs like an earlier one is a duplicate on the later row" do
      changeset = changeset([row("a", "Wheel throwing"), row("b", "wheel-throwing!")])

      # the message names the row already in the map, and says what to do
      assert errors_on(changeset) == %{
               skills: [
                 %{},
                 %{name: ["Wheel throwing is already in this map. Rename or remove one."]}
               ]
             }
    end

    test "names are required, at most 60 characters, and need a letter or digit" do
      rows = [row("a", nil), row("b", String.duplicate("x", 61)), row("c", "?!")]

      assert %{skills: [%{name: ["Name the skill."]}, %{name: [too_long]}, %{name: [no_slug]}]} =
               errors_on(changeset(rows))

      assert too_long == "Keep the name to 60 characters or fewer."
      assert no_slug == "Use letters or digits in the name."
    end

    test "hours outside the level's range are invalid" do
      changeset = changeset([row("a", "Wheel throwing", %{"level" => 2, "hours" => 40})])

      assert errors_on(changeset) == %{
               skills: [
                 %{
                   hours: [
                     "Working takes 3–16 h. Enter hours in that range, or pick proficient (9–48 h)."
                   ]
                 }
               ]
             }

      # the level offered is the nearest one whose range holds the hours
      too_few = changeset([row("a", "Centering", %{"level" => 4, "hours" => 10})])

      assert errors_on(too_few) == %{
               skills: [
                 %{
                   hours: [
                     "Expert takes 21–112 h. Enter hours in that range, or pick proficient (9–48 h)."
                   ]
                 }
               ]
             }

      # no level holds 200 hours, so there is none to offer
      none = changeset([row("a", "Kiln building", %{"level" => 4, "hours" => 200})])

      assert errors_on(none) == %{
               skills: [%{hours: ["Expert takes 21–112 h. Enter hours in that range."]}]
             }

      blank = changeset([row("a", "Kiln firing", %{"hours" => nil})])
      assert errors_on(blank) == %{skills: [%{hours: ["Enter the hours a beginner needs."]}]}

      not_whole = changeset([row("a", "Kiln firing", %{"hours" => "2.5"})])
      assert errors_on(not_whole) == %{skills: [%{hours: ["Enter whole hours, like 8."]}]}

      assert changeset([row("a", "Kiln firing", %{"level" => 4, "hours" => 112})]).valid?
    end

    test "a loop is invalid and names the skills in it" do
      changeset =
        changeset([
          row("x", "Trimming"),
          row("a", "A", %{"requires" => ["b"]}),
          row("b", "B", %{"requires" => ["a"]}),
          row("c", "Carving", %{"requires" => ["a"]})
        ])

      assert errors_on(changeset) == %{
               skills: ["These skills build on each other in a loop: A, B. Remove one of them."]
             }

      assert [{@loop, opts}] = Keyword.get_values(changeset.errors, :skills)
      assert opts[:validation] == :acyclic
    end

    test "a skill that requires itself is a loop" do
      changeset = changeset([row("a", "Trimming", %{"requires" => ["a"]})])

      assert errors_on(changeset) == %{
               skills: [
                 "These skills build on each other in a loop: Trimming. Remove one of them."
               ]
             }
    end

    test "requires ids that aren't in the map are dropped" do
      rows = [row("a", "Clay prep"), row("b", "Wheel throwing", %{"requires" => ["zzz", "a"]})]
      changeset = changeset(rows)

      assert changeset.valid?
      assert [%{requires: []}, %{requires: ["a"]}] = apply!(changeset).skills
    end

    test "dropping a row through skills_drop takes it out of the others' requires" do
      params = %{
        "title" => "Pottery",
        "skills" => %{
          "0" => row("a", "Clay prep", %{"level" => "1", "hours" => "2"}),
          "1" => row("b", "Wheel throwing", %{"requires" => ["a"]}),
          "2" => row("c", "Glazing", %{"requires" => ["a", "b"]})
        },
        "skills_drop" => ["0"]
      }

      changeset = Pack.changeset(%Pack{}, params)

      assert changeset.valid?
      assert [%{id: "b", requires: []}, %{id: "c", requires: ["b"]}] = apply!(changeset).skills
    end

    test "rows without an id, or with a taken one, get a fresh id above the highest row number" do
      rows = [
        row("row-7", "Clay prep"),
        row(nil, "Wheel throwing"),
        row("x", "Glazing"),
        row("", "Trimming"),
        row("x", "Kiln firing")
      ]

      ids = rows |> changeset() |> apply!() |> Map.fetch!(:skills) |> Enum.map(& &1.id)

      assert ids == ["row-7", "row-8", "x", "row-9", "row-10"]

      assert [%{id: "row-1"}] = apply!(changeset([row(nil, "Clay prep")])).skills
    end

    test "re-checking a built pack with no attrs checks every row again" do
      pack = %Pack{
        title: "Pottery",
        skills: [
          %Pack.Skill{id: "a", name: "A", hours: 8, requires: ["b"]},
          %Pack.Skill{id: "b", name: "B", hours: 8, requires: ["a"]}
        ]
      }

      assert errors_on(Pack.changeset(pack, %{})) == %{
               skills: ["These skills build on each other in a loop: A, B. Remove one of them."]
             }

      # The pack's own rows are cast again, so the old ones count as replaced.
      rows = Ecto.Changeset.get_embed(Pack.changeset(Pack.blank("Pottery"), %{}), :skills)
      assert [%{action: :replace}, row] = rows

      assert errors_on(row) == %{
               name: ["Name the skill."],
               hours: ["Enter the hours a beginner needs."]
             }
    end
  end

  test "hours_range/1 spans complexity 0.3 to 1.6 of each level's band hours" do
    assert Enum.map(1..4, &Pack.hours_range/1) == [1..3, 3..16, 9..48, 21..112]
  end

  test "complexity/2 is hours over the level's band hours, clamped and rounded" do
    assert Pack.complexity(10, 2) == 1.0
    assert Pack.complexity(100, 2) == 1.6
    assert Pack.complexity(1, 4) == 0.3
    assert Pack.complexity(10, 3) == 0.3333
    assert Pack.complexity(20, 3) == 0.6667
  end

  # 20 h at proficient once came back as 20.1 h (complexity 0.67, 1206 min).
  test "every hours value a level allows plans back to the minute" do
    for level <- 1..4, hours <- Pack.hours_range(level) do
      pack = apply!(changeset([row("a", "Glazing", %{"level" => level, "hours" => hours})]))

      assert {:ok, %Outcome{plan: %{steps: [step]}}} = Planning.build(plan_input(pack))
      assert step.base_minutes == hours * 60, "#{hours} h at level #{level}"
    end
  end

  test "to_graph/1 turns rows into custom skills and edges at the required skill's level" do
    pack = apply!(changeset(three_skills()))
    graph = Pack.to_graph(pack)

    assert {:ok,
            %Skill{
              key: "u-wheel-throwing",
              name: "Wheel throwing",
              category: nil,
              complexity: 0.8,
              origin: :user
            }} = Graph.skill(graph, "u-wheel-throwing")

    assert Graph.requires(graph, "u-wheel-throwing") == [{"u-clay-prep", 1}]
    assert Graph.requires(graph, "u-glazing") == [{"u-wheel-throwing", 2}]
    assert Graph.requires(graph, "u-clay-prep") == []
    assert graph.affinities == %{}
    assert Pack.key(hd(pack.skills)) == "u-clay-prep"
  end

  test "targets/1 asks for every skill at its level as a core AI target" do
    rows = [
      row("a", "Clay prep", %{"origin" => "ai"}),
      row("b", "Glazing", %{"level" => 3, "hours" => 20})
    ]

    assert Pack.targets(apply!(changeset(rows))) == [
             %Target{key: "u-clay-prep", level: 2, importance: :core, origin: :ai},
             %Target{key: "u-glazing", level: 3, importance: :core, origin: :ai}
           ]
  end

  test "blank/1 is one empty row with an id, titled after the topic" do
    assert %Pack{topic: "Pottery", title: "Pottery", kind: :project, skills: [skill]} =
             Pack.blank("Pottery")

    assert %Pack.Skill{id: id, name: nil, level: 2, hours: nil, requires: [], origin: :user} =
             skill

    assert is_binary(id)
  end

  test "the planner turns a map's hours into base minutes and orders its prerequisites first" do
    rows = [
      row("b", "Wheel throwing", %{"hours" => 8, "requires" => ["a"]}),
      row("a", "Clay prep", %{"level" => 1, "hours" => 2})
    ]

    assert {:ok, %Outcome{plan: plan}} = Planning.build(plan_input(apply!(changeset(rows))))

    assert [
             %{key: "u-clay-prep", base_minutes: 120},
             %{key: "u-wheel-throwing", base_minutes: 480, requires: ["u-clay-prep"]}
           ] = plan.steps
  end

  property "a generated map is valid, keeps its edges, and is acyclic within the complexity bounds" do
    check all(attrs <- Generators.pack_scenario()) do
      changeset = Pack.changeset(%Pack{}, attrs)

      assert changeset.valid?, inspect(errors_on(changeset))
      pack = apply!(changeset)
      assert Enum.map(pack.skills, & &1.requires) == Enum.map(attrs.skills, & &1.requires)

      graph = Pack.to_graph(pack)
      assert Graph.acyclic?(graph)
      assert map_size(graph.skills) == length(attrs.skills)
      assert Enum.all?(Map.values(graph.skills), &(&1.complexity >= 0.3 and &1.complexity <= 1.6))
    end
  end

  property "the planner puts every prerequisite before the skill that builds on it" do
    check all(attrs <- Generators.pack_scenario()) do
      pack = apply!(Pack.changeset(%Pack{}, attrs))
      input = plan_input(pack)

      assert {:ok, %Outcome{plan: plan}} = Planning.build(input)
      position = Map.new(plan.steps, &{&1.key, &1.position})
      assert map_size(position) == length(pack.skills)

      for {key, edges} <- input.graph.requires, {required, _level} <- edges do
        assert position[required] < position[key]
      end
    end
  end

  property "one edge back up the map always closes a loop that names both ends" do
    check all(
            attrs <- Generators.pack_scenario(),
            {from, to} <- member_of(back_edges(attrs.skills))
          ) do
      skills =
        Enum.map(attrs.skills, fn
          %{id: ^from} = skill -> %{skill | requires: [to | skill.requires]}
          skill -> skill
        end)

      changeset = Pack.changeset(%Pack{}, %{attrs | skills: skills})

      refute changeset.valid?
      assert [{@loop, opts}] = Keyword.get_values(changeset.errors, :skills)
      names = String.split(opts[:names], ", ")
      name = fn id -> Enum.find(skills, &(&1.id == id)).name end
      assert name.(from) in names
      assert name.(to) in names
    end
  end

  # Pairs {from, to} where `to` already builds on `from`, directly or not, so
  # "from requires to" closes a loop; a self-loop when the map has no edges.
  defp back_edges([first | _] = rows) do
    requires = Map.new(rows, &{&1.id, &1.requires})

    pairs =
      for row <- rows, below <- reach(requires, row.requires, MapSet.new()), do: {below, row.id}

    if pairs == [], do: [{first.id, first.id}], else: pairs
  end

  defp reach(requires, ids, seen) do
    Enum.reduce(ids, seen, fn id, seen ->
      if id in seen,
        do: seen,
        else: reach(requires, Map.fetch!(requires, id), MapSet.put(seen, id))
    end)
  end
end
