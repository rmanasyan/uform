defmodule Mix.Tasks.Uform.PlanTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Mix.Tasks.Uform.Plan

  defp run(args), do: capture_io(fn -> Plan.run(args) end)

  test "prints Alex's plan with every section" do
    out = run(["--from", "2026-12-07"])

    assert out =~ ~r/Elixir backend developer/i
    assert out =~ "Already met"
    assert out =~ "Skipped (you know it)"
    assert out =~ "Path"
    assert out =~ "Total"
    assert out =~ "Steady"
    assert out =~ "Sprint"
    assert out =~ "Gentle"
    assert out =~ ~r/Phoenix LiveView.*React\.js/
    assert out =~ ~r/fits deadline|over by \d+ days/

    assert out =~
             ~r/drop the recommended skills to save [\d.]+h and finish on \d{4}-\d{2}-\d{2} \((fits deadline|over by \d+ days)\)/
  end

  test "React experience lets Alex skip functional programming basics" do
    alias Uform.Demo.Personas
    alias Uform.Planning.{GapAnalysis, Planner}
    alias Uform.Skills.{Catalog, Graph}

    alex = Personas.alex()
    catalog = Catalog.dev()
    graph = Graph.new(catalog)
    {:ok, template} = Catalog.goal_template(catalog, alex.goal_template)
    analysis = GapAnalysis.analyze(graph, alex.levels, template.targets, MapSet.new())
    {:ok, plan} = Planner.plan(analysis, graph, alex.levels, alex.experience_years)

    assert %{transfer_from: "reactjs"} =
             Enum.find(plan.skipped, &(&1.key == "functional-programming"))

    refute Enum.any?(plan.steps, &(&1.key == "functional-programming"))
  end

  test "no step comes before its prerequisites" do
    out = run(["--from", "2026-12-07"])

    rows =
      for line <- String.split(out, "\n"),
          [_, pos, name] <- [Regex.run(~r/^\s+(\d+)\.\s+(.+?)\s{2,}/, line)],
          do: {String.to_integer(pos), String.trim(name), line}

    assert rows != []
    positions = Map.new(rows, fn {pos, name, _} -> {name, pos} end)
    assert Enum.map(rows, &elem(&1, 0)) == Enum.to_list(1..length(rows))

    for {pos, _name, line} <- rows,
        [_, reqs] <- [Regex.run(~r/needs: (.+)$/, line)],
        req <- String.split(reqs, ", "),
        req_pos = positions[req],
        do: assert(req_pos < pos, "#{req} must come before step #{pos}")
  end

  test "--pace marks the selected pace and shows its daily load" do
    sprint = run(["--from", "2026-12-07", "--pace", "sprint"])
    gentle = run(["--from", "2026-12-07", "--pace", "gentle"])

    assert sprint =~ ~r/▸ Sprint \(selected\)/
    refute sprint =~ "Steady (selected)"
    assert gentle =~ ~r/▸ Gentle \(selected\)/
    refute gentle =~ "Sprint (selected)"
    assert sprint =~ ~r/90 min per study day, 5 sessions/
    assert gentle =~ ~r/36 min per study day, 2 sessions/
    assert sprint != gentle
  end

  test "rejects bad input" do
    assert_raise Mix.Error, ~r/persona/i, fn -> run(["--persona", "zed"]) end
    assert_raise Mix.Error, ~r/pace/i, fn -> run(["--pace", "warp"]) end
    assert_raise Mix.Error, ~r/--from/, fn -> run(["--from", "soon"]) end
    assert_raise Mix.Error, fn -> run(["--bogus"]) end
  end
end
