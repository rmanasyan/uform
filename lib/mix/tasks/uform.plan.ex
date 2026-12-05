defmodule Mix.Tasks.Uform.Plan do
  @shortdoc "Prints a demo persona's learning plan"

  @moduledoc """
  Prints a persona's full learning plan: goal, what is already met, what is
  skipped because the learner already knows it, the ordered path, the total,
  and the finish date at each pace.

      mix uform.plan [--persona alex] [--pace steady] [--from YYYY-MM-DD]

  All planning happens in `Uform.Planning.build/1`; this task only formats
  the outcome. Needs neither the database nor the web endpoint.
  """

  use Mix.Task

  alias Uform.Demo.Personas
  alias Uform.Planning
  alias Uform.Planning.{Outcome, Step}
  alias Uform.Skills.{Catalog, Graph}

  @paces [sprint: "Sprint", steady: "Steady", gentle: "Gentle"]

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")

    {opts, _rest, invalid} =
      OptionParser.parse(args,
        strict: [persona: :string, pace: :string, from: :string]
      )

    if invalid != [], do: Mix.raise("Unknown or malformed option: #{inspect(invalid)}")

    persona = fetch_persona(Keyword.get(opts, :persona, "alex"))
    pace = parse_pace(Keyword.get(opts, :pace, "steady"))
    from = parse_from(Keyword.get(opts, :from))

    availability = %{persona.availability | pace: pace}
    catalog = Catalog.dev()
    graph = Graph.new(catalog)
    {:ok, template} = Catalog.goal_template(catalog, persona.goal_template)

    input = %{
      graph: graph,
      levels: persona.levels,
      experience_years: persona.experience_years,
      targets: template.targets,
      availability: availability,
      from: from
    }

    outcome =
      case Planning.build(input) do
        {:ok, outcome} -> outcome
        {:error, {:cycle, keys}} -> Mix.raise("Prerequisite cycle: #{Enum.join(keys, ", ")}")
      end

    # The plan uses → and −; make sure a latin1 terminal does not escape them.
    :io.setopts(:standard_io, encoding: :unicode)
    IO.puts(render(persona, template, graph, outcome, availability, from))
  end

  defp fetch_persona(name) do
    case Personas.fetch(name) do
      {:ok, persona} -> persona
      :error -> Mix.raise("Unknown persona #{inspect(name)} (try: alex)")
    end
  end

  defp parse_pace(name) do
    case Enum.find(@paces, fn {pace, _} -> Atom.to_string(pace) == name end) do
      {pace, _} -> pace
      nil -> Mix.raise("Bad --pace #{inspect(name)} (use sprint, steady or gentle)")
    end
  end

  defp parse_from(nil), do: Date.utc_today()

  defp parse_from(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> date
      _ -> Mix.raise("Bad --from #{inspect(text)} (use YYYY-MM-DD)")
    end
  end

  defp render(persona, template, graph, %Outcome{} = outcome, availability, from) do
    %Outcome{analysis: analysis, plan: plan, paces: paces} = outcome
    name = fn key -> display_name(graph, key) end

    [
      "Goal: #{template.title}",
      "Learner: #{persona.name}, #{persona.experience_years} years of experience, " <>
        "#{availability.weekly_minutes} min/week in #{availability.session_minutes}-min sessions, " <>
        "starting #{from}" <> deadline_text(availability.deadline),
      "",
      "Already met (#{length(analysis.met)})",
      "  " <> Enum.map_join(analysis.met, ", ", &name.(&1.key)),
      "",
      "Skipped (you know it) (#{length(plan.skipped)})",
      skipped_lines(plan.skipped, name),
      "",
      "Path (#{length(plan.steps)} steps)",
      path_lines(plan.steps, name),
      "",
      "Total: #{hours(plan.total_minutes)}",
      "",
      "Finish date by pace (from #{from})",
      pace_lines(paces, availability)
    ]
    |> List.flatten()
    |> Enum.join("\n")
  end

  defp skipped_lines([], _name), do: ["  none"]

  defp skipped_lines(skipped, name) do
    for %Step{} = s <- skipped do
      "  #{s.name} #{s.from}→#{s.to}" <> transfer_text(s, name)
    end
  end

  defp path_lines(steps, name) do
    width = steps |> Enum.map(&String.length(&1.name)) |> Enum.max(fn -> 0 end)

    for %Step{} = s <- steps do
      pos = s.position |> Integer.to_string() |> String.pad_leading(3)
      label = String.pad_trailing(s.name, width + 2)
      levels = String.pad_trailing("#{s.from}→#{s.to}", 5)
      time = String.pad_leading(hours(s.minutes), 6)

      pos <>
        ". #{label}#{levels}#{time}#{transfer_text(s, name)}" <>
        needs_text(s.requires, name)
    end
  end

  defp transfer_text(%Step{transfer_from: nil}, _name), do: ""

  defp transfer_text(%Step{discount: d, transfer_from: from}, name),
    do: "  −#{round(d * 100)}% from #{name.(from)}"

  defp needs_text([], _name), do: ""
  defp needs_text(reqs, name), do: "  needs: " <> Enum.map_join(reqs, ", ", name)

  defp pace_lines(paces, availability) do
    for {pace, label} <- @paces do
      selected? = pace == availability.pace
      marker = if selected?, do: "▸ ", else: "  "
      name = String.pad_trailing(label <> if(selected?, do: " (selected)", else: ""), 18)

      case Map.fetch!(paces, pace) do
        {:ok, schedule} ->
          [
            "#{marker}#{name} #{schedule.finish_on}  " <>
              deadline_status(schedule.finish_on, availability.deadline)
            | selected_lines(selected?, schedule, availability) ++
                Enum.map(
                  schedule.suggestions,
                  &"      - #{suggestion(&1, availability.deadline)}"
                )
          ]

        {:error, :no_study_time} ->
          "#{marker}#{name} not enough weekly time"
      end
    end
  end

  defp selected_lines(false, _schedule, _availability), do: []

  defp selected_lines(true, schedule, availability) do
    sessions = ceil(schedule.daily_minutes / availability.session_minutes)

    [
      "      #{schedule.daily_minutes} min per study day, #{sessions} sessions of up to " <>
        "#{availability.session_minutes} min"
    ]
  end

  defp deadline_status(_finish, nil), do: ""
  defp deadline_status(nil, _deadline), do: "fits deadline"

  defp deadline_status(finish, deadline) do
    case Date.diff(finish, deadline) do
      over when over > 0 -> "over by #{over} days"
      _ -> "fits deadline"
    end
  end

  defp suggestion({:switch_pace, pace, date}, _deadline),
    do: "switch to #{@paces[pace]} pace to finish on #{date}"

  defp suggestion({:drop_recommended, minutes, nil}, _deadline),
    do: "drop the recommended skills to save #{hours(minutes)}, leaving nothing to study"

  defp suggestion({:drop_recommended, minutes, finish}, deadline),
    do:
      "drop the recommended skills to save #{hours(minutes)} and finish on #{finish} " <>
        "(#{deadline_status(finish, deadline)})"

  defp suggestion({:extend_deadline, date}, _deadline), do: "extend the deadline to #{date}"

  defp deadline_text(nil), do: ""
  defp deadline_text(date), do: ", deadline #{date}"

  defp hours(minutes), do: "#{:erlang.float_to_binary(minutes / 60, decimals: 1)}h"

  defp display_name(graph, key) do
    case Graph.skill(graph, key) do
      {:ok, skill} -> skill.name
      :error -> key
    end
  end
end
