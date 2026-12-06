defmodule UformWeb.PlanTextTest do
  use ExUnit.Case, async: true

  alias Uform.Paths.{PathStep, Progress}
  alias Uform.Planning.{Estimator, Schedule, Step}
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.{Format, PlanText}

  doctest PlanText

  @names %{"ecto" => "Ecto", "phoenix" => "Phoenix", "reactjs" => "React.js"}

  describe "reasons/3" do
    test "an optional goal skill is recommended, not required" do
      reasons = [:goal, {:prerequisite_of, "ecto"}]

      assert PlanText.reasons(reasons, @names, :recommended) == [
               "Recommended for this goal",
               "Needed for Ecto"
             ]

      assert PlanText.reasons([%{"kind" => "goal"}], @names, :recommended) ==
               ["Recommended for this goal"]
    end

    test "a core goal skill is required, as reasons/2 says" do
      assert PlanText.reasons([:goal], @names, :core) == ["Goal requires it"]
      assert PlanText.reasons([:goal], @names) == ["Goal requires it"]
    end
  end

  test "origins/1 maps every skill key to its origin" do
    graph = Graph.new(Catalog.dev())
    origins = PlanText.origins(graph)

    assert origins["reactjs"] == :kit
    assert origins["elixir"] == :added
    assert map_size(origins) == map_size(graph.skills)
    assert Enum.all?(Map.values(origins), &(&1 in [:kit, :added, :user, :ai]))
  end

  describe "selected_schedule/1 and finish_on/1" do
    defp progress(paces, selected) do
      %Progress{
        path: nil,
        next_step: nil,
        done_count: 0,
        step_count: 0,
        remaining_minutes: 0,
        paces: paces,
        selected: selected,
        missed_this_week: 0,
        logged_today: 0,
        step_remaining: %{}
      }
    end

    test "is the schedule at the selected pace" do
      steady = %Schedule{
        sessions: [],
        finish_on: ~D[2027-03-01],
        total_minutes: 60,
        daily_minutes: 20,
        pace: :steady
      }

      progress =
        progress(
          %{sprint: {:error, :no_study_time}, steady: {:ok, steady}, gentle: {:ok, steady}},
          :steady
        )

      assert PlanText.selected_schedule(progress) == steady
      assert PlanText.finish_on(progress) == ~D[2027-03-01]
    end

    test "is nil without study time" do
      no_time = {:error, :no_study_time}
      progress = progress(%{sprint: no_time, steady: no_time, gentle: no_time}, :gentle)

      assert PlanText.selected_schedule(progress) == nil
      assert PlanText.finish_on(progress) == nil
    end
  end

  describe "skipped_reason/2" do
    @under Estimator.skip_below_minutes() |> Format.duration() |> String.replace(" ", "\u00A0")

    defp step(discount) do
      %Step{
        key: "liveview",
        name: "LiveView",
        from: 0,
        to: 2,
        minutes: 10,
        base_minutes: 40,
        importance: :core,
        discount: discount
      }
    end

    test "names the transfer that leaves too little to study" do
      step = %{step(0.35) | transfer_from: "reactjs"}

      assert PlanText.skipped_reason(step, @names) ==
               "−35% from React.js leaves under #{@under}."
    end

    test "says the step is too small without a transfer" do
      step = step(0.0)

      assert PlanText.skipped_reason(step, @names) ==
               "Under #{@under} of study, so uform skips it."
    end

    test "says the learner skipped a positioned stored step" do
      learner = %PathStep{status: :skipped, position: 4, discount: 0.35, transfer_from: "reactjs"}
      planner = %{learner | position: nil}

      assert PlanText.skipped_reason(learner, @names) == "You skipped it."
      assert PlanText.skipped_reason(planner, @names) =~ "from React.js leaves under"
    end
  end

  describe "reasons/2" do
    test "puts the goal first and joins every prerequisite_of on one line" do
      reasons = [{:prerequisite_of, "ecto"}, :goal, {:prerequisite_of, "phoenix"}]

      assert PlanText.reasons(reasons, @names) == [
               "Goal requires it",
               "Needed for Ecto and Phoenix"
             ]
    end

    test "reads stored maps the same way" do
      reasons = [
        %{"kind" => "prerequisite_of", "key" => "ecto"},
        %{"kind" => "goal"},
        %{"kind" => "prerequisite_of", "key" => "phoenix"}
      ]

      assert PlanText.reasons(reasons, @names) == [
               "Goal requires it",
               "Needed for Ecto and Phoenix"
             ]
    end

    test "has no lines for no reasons" do
      assert PlanText.reasons([], @names) == []
    end
  end

  describe "today_session/2" do
    defp schedule(sessions) do
      %Schedule{
        sessions: sessions,
        finish_on: nil,
        total_minutes: 0,
        daily_minutes: 20,
        pace: :steady
      }
    end

    defp session(date, minutes \\ 20), do: %{date: date, step_key: "elixir", minutes: minutes}

    test "sums the sessions scheduled today" do
      today = ~D[2026-12-05]

      assert PlanText.today_session(schedule([session(today), session(today)]), today) ==
               {:today, 40}
    end

    test "points at the first session when nothing is scheduled today" do
      monday = ~D[2026-12-07]

      assert PlanText.today_session(schedule([session(monday)]), ~D[2026-12-05]) ==
               {:next, monday}
    end

    test "is :none without sessions" do
      assert PlanText.today_session(schedule([]), ~D[2026-12-05]) == :none
    end
  end

  describe "today_progress/3" do
    defp day_schedule(sessions, daily) do
      %Schedule{
        sessions: sessions,
        finish_on: nil,
        total_minutes: 0,
        daily_minutes: daily,
        pace: :steady
      }
    end

    defp at(date, minutes), do: %{date: date, step_key: "elixir", minutes: minutes}

    test "counts today's logged minutes against the day's total" do
      today = ~D[2026-12-07]
      schedule = day_schedule([at(today, 20), at(today, 20), at(today, 20)], 60)

      assert PlanText.today_progress(schedule, today, 0) == {:today, 60, 60}
      assert PlanText.today_progress(schedule, today, 25) == {:today, 60, 35}
      assert PlanText.today_progress(schedule, today, 60) == {:today, 60, 0}
    end

    test "keeps the day's total when logging shrinks what is left to schedule" do
      today = ~D[2026-12-07]
      # 30 minutes of work were left; after logging 20 the schedule holds 10
      assert PlanText.today_progress(day_schedule([at(today, 10)], 60), today, 20) ==
               {:today, 30, 10}
    end

    test "passes the next session or none through" do
      monday = ~D[2026-12-07]
      schedule = day_schedule([at(monday, 20)], 20)

      assert PlanText.today_progress(schedule, ~D[2026-12-05], 15) == {:next, monday}
      assert PlanText.today_progress(day_schedule([], 20), monday, 0) == :none
    end
  end

  describe "replan_sentences/2" do
    @diff %{
      "added" => [%{"key" => "docker", "to" => 2}],
      "removed" => [%{"key" => "sql", "to" => 2}],
      "moved" => [],
      "delta_minutes" => 270,
      "delta_finish_days" => 3
    }
    @replan_names %{"docker" => "Docker", "sql" => "SQL", "ecto" => "Ecto"}

    test "names what was added and dropped, then the hours and the finish date" do
      assert PlanText.replan_sentences(@diff, @replan_names) == [
               "This version adds Docker and drops SQL.",
               "That's 4.5\u00A0h more study, and the finish moves 3\u00A0days later."
             ]
    end

    test "a removal that saves time and moves the finish sooner" do
      diff = %{@diff | "added" => [], "removed" => [%{"key" => "docker", "to" => 2}]}

      assert PlanText.replan_sentences(
               %{diff | "delta_minutes" => -90, "delta_finish_days" => -1},
               @replan_names
             ) ==
               [
                 "This version drops Docker.",
                 "That's 1.5\u00A0h less study, and the finish moves 1\u00A0day sooner."
               ]
    end

    test "a skill whose target went up is raised, not added and dropped" do
      diff = %{
        @diff
        | "added" => [%{"key" => "ecto", "to" => 3}],
          "removed" => [%{"key" => "ecto", "to" => 2}]
      }

      assert [first, _] = PlanText.replan_sentences(diff, @replan_names)
      assert first == "This version raises Ecto to proficient."
    end

    test "a lowered target sits with what else changed" do
      diff = %{
        @diff
        | "added" => [%{"key" => "docker", "to" => 2}, %{"key" => "ecto", "to" => 1}],
          "removed" => [%{"key" => "ecto", "to" => 3}, %{"key" => "sql", "to" => 2}]
      }

      assert [first, _] = PlanText.replan_sentences(diff, @replan_names)
      assert first == "This version adds Docker, lowers Ecto to aware and drops SQL."
    end

    test "moved steps are counted" do
      diff = %{
        "added" => [],
        "removed" => [],
        "moved" => [%{"key" => "sql", "to" => 1}, %{"key" => "ecto", "to" => 2}],
        "delta_minutes" => 0,
        "delta_finish_days" => 0
      }

      assert PlanText.replan_sentences(diff, @replan_names) ==
               ["This version reorders 2 steps.", "The finish date stays the same."]
    end

    test "no step changes with a changed week" do
      diff = %{
        "added" => [],
        "removed" => [],
        "moved" => [],
        "delta_minutes" => 0,
        "delta_finish_days" => 2,
        "budget_changed" => true
      }

      assert PlanText.replan_sentences(diff, @replan_names) ==
               ["Same steps. Your week changed, so the dates moved."]
    end

    test "no step changes and no week change" do
      diff = %{
        "added" => [],
        "removed" => [],
        "moved" => [],
        "delta_minutes" => 30,
        "delta_finish_days" => nil
      }

      assert PlanText.replan_sentences(diff, @replan_names) ==
               ["Same steps in the same order.", "That's 30\u00A0min more study."]
    end

    test "numbers are joined to their units with no-break spaces" do
      [_, second] = PlanText.replan_sentences(@diff, @replan_names)
      assert second =~ "4.5\u00A0h"
      assert second =~ "3\u00A0days"
      refute second =~ "4.5 h"
      refute second =~ "3 days"
    end

    test "replan_figures words the changes the way the app does" do
      assert PlanText.replan_figures(@diff) == %{study: "+4.5 h", finish: "3 days later"}

      assert PlanText.replan_figures(%{"delta_minutes" => 0, "delta_finish_days" => nil}) ==
               %{study: nil, finish: nil}
    end

    test "an unknown key shows as itself" do
      diff = %{@diff | "removed" => [], "added" => [%{"key" => "u-zig", "to" => 1}]}
      assert ["This version adds u-zig." | _] = PlanText.replan_sentences(diff, %{})
    end
  end

  describe "calendar_reading/2 and checklist_reading/1" do
    defp export_progress(sessions) do
      steady = if sessions, do: {:ok, schedule(sessions)}, else: {:error, :no_study_time}

      %{
        progress(
          %{sprint: {:error, :no_study_time}, steady: steady, gentle: {:error, :no_study_time}},
          :steady
        )
        | step_count: 10,
          done_count: 2
      }
    end

    test "counts the distinct study days, from the first to the last" do
      today = ~D[2026-12-06]

      sessions =
        for date <- [~D[2026-12-07], ~D[2026-12-07], ~D[2026-12-08], ~D[2027-05-07]],
            do: session(date)

      # a date's spaces are no-break spaces, so it never wraps apart
      assert PlanText.calendar_reading(export_progress(sessions), today) ==
               "3 study days, Mon\u00A07\u00A0Dec to Fri\u00A07\u00A0May\u00A02027"
    end

    test "one study day names its date" do
      progress = export_progress([session(~D[2026-12-07]), session(~D[2026-12-07])])

      assert PlanText.calendar_reading(progress, ~D[2026-12-06]) ==
               "1 study day, Mon\u00A07\u00A0Dec"
    end

    test "no study time, or nothing left to schedule, says so" do
      assert PlanText.calendar_reading(export_progress(nil), ~D[2026-12-06]) ==
               "No study days scheduled"

      assert PlanText.calendar_reading(export_progress([]), ~D[2026-12-06]) ==
               "No study days scheduled"
    end

    test "the checklist counts the steps and the done ones" do
      assert PlanText.checklist_reading(export_progress([])) == "10 steps, 2 done"
      one = %{export_progress([]) | step_count: 1, done_count: 0}
      assert PlanText.checklist_reading(one) == "1 step, 0 done"
    end
  end
end
