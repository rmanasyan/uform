defmodule UformWeb.PlanTextTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.Schedule
  alias UformWeb.PlanText

  doctest PlanText

  @names %{"ecto" => "Ecto", "phoenix" => "Phoenix"}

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
end
