defmodule Uform.Planning.SchedulerTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Planning.{Availability, Schedule, Scheduler, Step}

  # 2026-12-07 is a Monday.
  @monday ~D[2026-12-07]

  defp step(key, minutes, opts \\ []) do
    %Step{
      key: key,
      name: key,
      from: 0,
      to: 1,
      minutes: minutes,
      base_minutes: minutes,
      importance: opts[:importance] || :core,
      status: opts[:status] || :pending
    }
  end

  defp avail(opts) do
    struct!(Availability, Keyword.merge([weekly_minutes: 180, study_days: [1, 3, 5]], opts))
  end

  test "splits steps into sessions on study days only" do
    {:ok, s} = Scheduler.schedule([step("a", 90)], avail([]), @monday)

    assert s.daily_minutes == 60

    assert s.sessions == [
             %{date: ~D[2026-12-07], step_key: "a", minutes: 20},
             %{date: ~D[2026-12-07], step_key: "a", minutes: 20},
             %{date: ~D[2026-12-07], step_key: "a", minutes: 20},
             %{date: ~D[2026-12-09], step_key: "a", minutes: 20},
             %{date: ~D[2026-12-09], step_key: "a", minutes: 10}
           ]

    assert s.finish_on == ~D[2026-12-09]
  end

  test "carries a step over to the next study day" do
    {:ok, s} = Scheduler.schedule([step("a", 50), step("b", 30)], avail([]), @monday)

    assert Enum.map(s.sessions, &{&1.date, &1.step_key, &1.minutes}) == [
             {~D[2026-12-07], "a", 20},
             {~D[2026-12-07], "a", 20},
             {~D[2026-12-07], "a", 10},
             {~D[2026-12-07], "b", 10},
             {~D[2026-12-09], "b", 20}
           ]
  end

  test "starts on the next study day when from is not one" do
    {:ok, s} = Scheduler.schedule([step("a", 10)], avail([]), ~D[2026-12-08])
    assert [%{date: ~D[2026-12-09]}] = s.sessions
  end

  test "only pending steps are scheduled" do
    steps = [step("a", 30, status: :done), step("b", 20, status: :skipped), step("c", 20)]
    {:ok, s} = Scheduler.schedule(steps, avail([]), @monday)
    assert s.total_minutes == 20
    assert Enum.map(s.sessions, & &1.step_key) == ["c"]
  end

  test "pace multiplies daily minutes" do
    paces = Scheduler.compare_paces([step("a", 600)], avail([]), @monday)
    assert Map.keys(paces) |> Enum.sort() == [:gentle, :sprint, :steady]
    %{sprint: {:ok, sprint}, steady: {:ok, steady}, gentle: {:ok, gentle}} = paces

    assert sprint.daily_minutes == 90
    assert steady.daily_minutes == 60
    assert gentle.daily_minutes == 36
    assert Date.compare(sprint.finish_on, steady.finish_on) == :lt
    assert Date.compare(steady.finish_on, gentle.finish_on) == :lt
    assert {sprint.pace, steady.pace, gentle.pace} == {:sprint, :steady, :gentle}
  end

  test "compare_paces keeps a pace with no study time as an error" do
    av = avail(weekly_minutes: 4, study_days: [1, 2, 3, 4, 5, 6, 7])
    paces = Scheduler.compare_paces([step("a", 10)], av, @monday)

    assert {:ok, _} = paces.sprint
    assert {:ok, _} = paces.steady
    assert paces.gentle == {:error, :no_study_time}
  end

  test "invalid session length or study days are errors, not loops" do
    steps = [step("a", 10)]

    assert Scheduler.schedule(steps, avail(session_minutes: 0), @monday) ==
             {:error, :no_study_time}

    assert Scheduler.schedule(steps, avail(session_minutes: -5), @monday) ==
             {:error, :no_study_time}

    assert Scheduler.schedule(steps, avail(study_days: [8]), @monday) == {:error, :no_study_time}

    assert Scheduler.schedule(steps, avail(study_days: [0, 9]), @monday) ==
             {:error, :no_study_time}
  end

  test "negative weekly minutes is an error, not a loop" do
    assert Scheduler.schedule([step("a", 10)], avail(weekly_minutes: -60), @monday) ==
             {:error, :no_study_time}
  end

  test "out-of-range study days are ignored" do
    {:ok, s} = Scheduler.schedule([step("a", 10)], avail(study_days: [1, 8, 1]), @monday)
    assert s.daily_minutes == 180
  end

  test "finish_on is the last session date; empty plan gives nil" do
    {:ok, s} = Scheduler.schedule([step("a", 130)], avail([]), @monday)
    assert s.finish_on == List.last(s.sessions).date
    assert s.finish_on == ~D[2026-12-11]

    {:ok, empty} = Scheduler.schedule([], avail(deadline: ~D[2026-12-31]), @monday)
    assert empty.sessions == []
    assert empty.finish_on == nil
    assert empty.fits_deadline == true
    assert empty.suggestions == []
  end

  test "no deadline means fits_deadline is nil and no suggestions" do
    {:ok, s} = Scheduler.schedule([step("a", 600)], avail([]), @monday)
    assert s.fits_deadline == nil
    assert s.suggestions == []
  end

  test "deadline met gives no suggestions" do
    {:ok, s} =
      Scheduler.schedule([step("a", 60)], avail(deadline: ~D[2026-12-07]), @monday)

    assert s.fits_deadline == true
    assert s.suggestions == []
  end

  test "over-deadline paths get suggestions" do
    steps = [step("a", 300), step("b", 120, importance: :recommended)]
    deadline = ~D[2026-12-21]
    {:ok, s} = Scheduler.schedule(steps, avail(deadline: deadline, pace: :gentle), @monday)

    assert s.fits_deadline == false
    assert Date.compare(s.finish_on, deadline) == :gt

    assert [{:switch_pace, :sprint, sprint_finish}, {:switch_pace, :steady, steady_finish} | rest] =
             s.suggestions

    assert Date.compare(sprint_finish, deadline) != :gt
    assert Date.compare(steady_finish, deadline) != :gt
    # Without b, a alone needs 300 / 36 -> 9 study days: still past the deadline.
    assert rest == [{:drop_recommended, 120, ~D[2026-12-25]}, {:extend_deadline, s.finish_on}]
  end

  test "drop_recommended carries the finish date without the recommended steps" do
    # 420 min at 60 a day ends Dec 21; sprint (90 a day) ends Dec 16, both past Dec 11.
    steps = [step("a", 120), step("b", 300, importance: :recommended)]
    {:ok, s} = Scheduler.schedule(steps, avail(deadline: ~D[2026-12-11]), @monday)

    assert s.suggestions == [
             {:drop_recommended, 300, ~D[2026-12-09]},
             {:extend_deadline, ~D[2026-12-21]}
           ]
  end

  test "dropping every pending step leaves no finish date" do
    steps = [step("a", 30, status: :done), step("b", 300, importance: :recommended)]
    {:ok, s} = Scheduler.schedule(steps, avail(deadline: ~D[2026-12-07]), @monday)

    assert {:drop_recommended, 300, nil} in s.suggestions
  end

  test "only paces that fit are suggested" do
    # steady needs 420/60 = 7 days (finishes Dec 21); sprint 420/90 = 5 days.
    {:ok, s} =
      Scheduler.schedule([step("a", 420)], avail(deadline: ~D[2026-12-16]), @monday)

    assert s.fits_deadline == false

    assert s.suggestions == [
             {:switch_pace, :sprint, ~D[2026-12-16]},
             {:extend_deadline, s.finish_on}
           ]
  end

  test "no study days or zero minutes is an error" do
    assert Scheduler.schedule([step("a", 10)], avail(study_days: []), @monday) ==
             {:error, :no_study_time}

    assert Scheduler.schedule([step("a", 10)], avail(weekly_minutes: 0), @monday) ==
             {:error, :no_study_time}

    # rounds to zero minutes a day
    assert Scheduler.schedule(
             [step("a", 10)],
             avail(weekly_minutes: 1, study_days: [1, 2, 3, 4, 5, 6, 7], pace: :gentle),
             @monday
           ) ==
             {:error, :no_study_time}
  end

  property "sessions add up, respect the daily cap, study days and step order" do
    check all(
            steps <- step_list(),
            av <- availability(),
            max_runs: 100
          ) do
      {:ok, %Schedule{} = s} = Scheduler.schedule(steps, av, @monday)

      for %Step{key: key, minutes: m} <- steps do
        assert sum(s.sessions, &(&1.step_key == key)) == m
      end

      assert Enum.all?(s.sessions, &(&1.minutes in 1..av.session_minutes))

      s.sessions
      |> Enum.group_by(& &1.date)
      |> Enum.each(fn {date, sessions} ->
        assert Date.day_of_week(date) in av.study_days
        assert Enum.sum(Enum.map(sessions, & &1.minutes)) <= s.daily_minutes
      end)

      assert s.sessions == Enum.sort_by(s.sessions, & &1.date, Date)

      order = s.sessions |> Enum.map(& &1.step_key) |> Enum.dedup()
      assert order == Enum.map(steps, & &1.key)
      assert s.total_minutes == Enum.sum(Enum.map(steps, & &1.minutes))
    end
  end

  defp sum(sessions, filter),
    do: sessions |> Enum.filter(filter) |> Enum.map(& &1.minutes) |> Enum.sum()

  defp step_list do
    StreamData.integer(1..600)
    |> StreamData.list_of(min_length: 0, max_length: 8)
    |> StreamData.map(fn mins ->
      mins |> Enum.with_index(1) |> Enum.map(fn {m, i} -> step("s#{i}", m) end)
    end)
  end

  defp availability do
    gen all(
          weekly <- StreamData.integer(30..900),
          days <-
            StreamData.map(
              StreamData.list_of(StreamData.integer(1..7), min_length: 1),
              &Enum.uniq/1
            ),
          session <- StreamData.integer(10..60),
          pace <- StreamData.member_of([:sprint, :steady, :gentle])
        ) do
      %Availability{
        weekly_minutes: weekly,
        study_days: days,
        session_minutes: session,
        pace: pace
      }
    end
  end
end
