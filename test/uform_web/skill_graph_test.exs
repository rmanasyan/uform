defmodule UformWeb.SkillGraphTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.{Requirement, Step}
  alias Uform.Skills.Pack
  alias UformWeb.{GraphLayout, SkillGraph}

  doctest UformWeb.SkillGraph

  defp req(key, reasons, current \\ 0),
    do: %Requirement{key: key, current: current, target: 2, importance: :core, reasons: reasons}

  defp step(key, minutes, reasons \\ []) do
    %Step{
      key: key,
      name: key,
      from: 0,
      to: 2,
      minutes: minutes,
      base_minutes: minutes,
      importance: :core,
      reasons: reasons
    }
  end

  # Gaps' assigns for a small goal: Phoenix and Ecto for the goal, Elixir
  # needed first, HTML known, functional programming covered (skipped by the
  # planner), and SQL (a prerequisite of Ecto) and Docker removed. Docker
  # builds on HTML, a node, and on Linux, which isn't one.
  defp assigns do
    fp = step("functional-programming", 20, [{:prerequisite_of, "elixir"}])

    %{
      for_goal: [req("phoenix", [:goal]), req("ecto", [:goal])],
      needed_first: [req("elixir", [{:prerequisite_of, "ecto"}, {:prerequisite_of, "phoenix"}])],
      met: [req("html", [{:prerequisite_of, "phoenix"}], 3)],
      skipped: [fp],
      removed: [%{key: "sql", needed_by: ["ecto"]}, %{key: "docker", needed_by: nil}],
      requires: %{"sql" => [], "docker" => ["html", "linux"]},
      steps: %{
        "phoenix" => step("phoenix", 384),
        "ecto" => step("ecto", 45),
        "elixir" => step("elixir", 600),
        "functional-programming" => fp
      },
      names: %{
        "phoenix" => "Phoenix",
        "ecto" => "Ecto",
        "elixir" => "Elixir",
        "html" => "HTML",
        "functional-programming" => "Functional programming",
        "sql" => "SQL"
      }
    }
  end

  test "gives each skill its tone, name and detail" do
    {nodes, _edges} = SkillGraph.from_gaps(assigns())

    assert Enum.sort_by(nodes, & &1.key) == [
             %{key: "docker", label: "docker", detail: "removed", tone: :excluded},
             %{key: "ecto", label: "Ecto", detail: "45 min", tone: :goal},
             %{key: "elixir", label: "Elixir", detail: "10 h", tone: :gap},
             %{
               key: "functional-programming",
               label: "Functional programming",
               detail: "covered",
               tone: :known
             },
             %{key: "html", label: "HTML", detail: "known", tone: :known},
             %{key: "phoenix", label: "Phoenix", detail: "6.4 h", tone: :goal},
             %{key: "sql", label: "SQL", detail: "removed", tone: :excluded}
           ]
  end

  test "draws an edge from each prerequisite to what builds on it" do
    {_nodes, edges} = SkillGraph.from_gaps(assigns())

    assert Enum.sort(edges) == [
             {"elixir", "ecto"},
             {"elixir", "phoenix"},
             {"functional-programming", "elixir"},
             {"html", "docker"},
             {"html", "phoenix"},
             {"sql", "ecto"}
           ]
  end

  test "a removed skill sits right of what it builds on, not in the first column" do
    {nodes, edges} = SkillGraph.from_gaps(assigns())
    placed = nodes |> GraphLayout.layout(edges) |> Map.fetch!(:nodes) |> Map.new(&{&1.key, &1})

    assert placed["docker"].layer > placed["html"].layer
  end

  test "a removed prerequisite still sits left of the skill that needs it" do
    {nodes, edges} = SkillGraph.from_gaps(assigns())
    placed = nodes |> GraphLayout.layout(edges) |> Map.fetch!(:nodes) |> Map.new(&{&1.key, &1})

    assert placed["sql"].tone == :excluded
    assert placed["sql"].layer < placed["ecto"].layer
  end

  describe "from_pack/1" do
    # Wedging, then throwing, then glazing; trimming builds on throwing too.
    defp pack do
      %Pack{
        title: "Pottery",
        skills: [
          %Pack.Skill{id: "wedging", name: "Wedging clay", level: 1, hours: 2},
          %Pack.Skill{
            id: "throwing",
            name: "Throwing",
            level: 2,
            hours: 12,
            requires: ["wedging"]
          },
          %Pack.Skill{id: "glazing", name: "Glazing", level: 2, hours: 8, requires: ["throwing"]},
          %Pack.Skill{
            id: "trimming",
            name: "Trimming",
            level: 3,
            hours: 30,
            requires: ["throwing"]
          }
        ]
      }
    end

    test "makes the skills nothing builds on the goal's, with each row's hours" do
      {nodes, _edges} = SkillGraph.from_pack(pack())

      assert nodes == [
               %{key: "u-wedging-clay", label: "Wedging clay", detail: "2 h", tone: :gap},
               %{key: "u-throwing", label: "Throwing", detail: "12 h", tone: :gap},
               %{key: "u-glazing", label: "Glazing", detail: "8 h", tone: :goal},
               %{key: "u-trimming", label: "Trimming", detail: "30 h", tone: :goal}
             ]
    end

    test "draws an edge from each row to the rows that build on it" do
      {_nodes, edges} = SkillGraph.from_pack(pack())

      assert Enum.sort(edges) == [
               {"u-throwing", "u-glazing"},
               {"u-throwing", "u-trimming"},
               {"u-wedging-clay", "u-throwing"}
             ]
    end

    test "gives each node the plan's estimate when there is one" do
      minutes = %{"u-throwing" => 648, "u-glazing" => 432}
      {nodes, _edges} = SkillGraph.from_pack(pack(), minutes)

      assert Enum.map(nodes, &{&1.key, &1.detail}) == [
               {"u-wedging-clay", "2 h"},
               {"u-throwing", "10.8 h"},
               {"u-glazing", "7.2 h"},
               {"u-trimming", "30 h"}
             ]
    end

    test "an empty pack has no nodes" do
      assert SkillGraph.from_pack(%Pack{skills: []}) == {[], []}
    end
  end
end
