defmodule Uform.Planning.Scheduler do
  @moduledoc """
  Lays an ordered path out as short study sessions on the learner's study
  days, and checks the result against an optional deadline.
  """

  alias Uform.Planning.{Availability, Schedule, Step}

  @multipliers %{sprint: 1.5, steady: 1.0, gentle: 0.6}
  @paces [:sprint, :steady, :gentle]

  @doc """
  Schedules the pending steps of `steps` from `from` (inclusive).

  Each study day holds `round(weekly_minutes * pace / study_days)` minutes,
  filled in sessions of at most `session_minutes`; a step that does not fit
  in the day carries over to the next study day. Returns
  `{:error, :no_study_time}` when there is no time to study at all.

  When the path misses `availability.deadline`, `suggestions` lists, in
  order: each faster pace that fits, with its finish date; dropping the
  pending `:recommended` steps, with the minutes saved and the finish date
  without them (which may still miss the deadline, or be `nil` when nothing
  is left); and extending the deadline to `finish_on`.
  """
  @spec schedule([Step.t()], Availability.t(), Date.t()) ::
          {:ok, Schedule.t()} | {:error, :no_study_time}
  def schedule(steps, %Availability{} = availability, %Date{} = from) do
    with {:ok, schedule} <- build(steps, availability, from) do
      {:ok, apply_deadline(schedule, steps, availability, from)}
    end
  end

  @doc """
  Schedules the same path at each pace, for side-by-side comparison.
  Every pace is present; each value is the result of `schedule/3`, so a pace
  with no study time is `{:error, :no_study_time}`.
  """
  @spec compare_paces([Step.t()], Availability.t(), Date.t()) :: %{
          sprint: {:ok, Schedule.t()} | {:error, :no_study_time},
          steady: {:ok, Schedule.t()} | {:error, :no_study_time},
          gentle: {:ok, Schedule.t()} | {:error, :no_study_time}
        }
  def compare_paces(steps, %Availability{} = availability, %Date{} = from) do
    Map.new(@paces, &{&1, schedule(steps, %{availability | pace: &1}, from)})
  end

  defp build(steps, availability, from) do
    availability = %{availability | study_days: valid_days(availability.study_days)}

    case daily_minutes(availability) do
      daily when daily <= 0 ->
        {:error, :no_study_time}

      daily ->
        pending = Enum.filter(steps, &(&1.status == :pending and &1.minutes > 0))

        sessions =
          fill(pending, availability, daily, next_study_day(from, availability), daily, [])

        {:ok,
         %Schedule{
           sessions: sessions,
           finish_on: sessions |> List.last() |> then(&(&1 && &1.date)),
           total_minutes: Step.pending_minutes(steps),
           daily_minutes: daily,
           pace: availability.pace
         }}
    end
  end

  defp valid_days(days), do: days |> Enum.filter(&(&1 in 1..7)) |> Enum.uniq()

  defp daily_minutes(%Availability{study_days: []}), do: 0
  defp daily_minutes(%Availability{session_minutes: m}) when m < 1, do: 0
  defp daily_minutes(%Availability{weekly_minutes: w}) when w < 1, do: 0

  defp daily_minutes(%Availability{} = a) do
    round(a.weekly_minutes * Map.fetch!(@multipliers, a.pace) / length(a.study_days))
  end

  # Walks study days, giving `left` minutes of room to each day.
  defp fill([], _a, _daily, _day, _left, acc), do: Enum.reverse(acc)

  defp fill([%Step{} = step | rest], a, daily, day, left, acc) do
    chunk = Enum.min([a.session_minutes, step.minutes, left])
    session = %{date: day, step_key: step.key, minutes: chunk}
    remaining = step.minutes - chunk
    left = left - chunk
    rest = if remaining > 0, do: [%{step | minutes: remaining} | rest], else: rest

    if left == 0 do
      fill(rest, a, daily, next_study_day(Date.add(day, 1), a), daily, [session | acc])
    else
      fill(rest, a, daily, day, left, [session | acc])
    end
  end

  defp next_study_day(date, %Availability{study_days: days} = a) do
    if Date.day_of_week(date) in days,
      do: date,
      else: next_study_day(Date.add(date, 1), a)
  end

  defp apply_deadline(schedule, _steps, %Availability{deadline: nil}, _from), do: schedule

  defp apply_deadline(%Schedule{finish_on: nil} = schedule, _steps, _a, _from),
    do: %{schedule | fits_deadline: true}

  defp apply_deadline(schedule, steps, %Availability{deadline: deadline} = a, from) do
    if Date.compare(schedule.finish_on, deadline) != :gt do
      %{schedule | fits_deadline: true}
    else
      %{schedule | fits_deadline: false, suggestions: suggestions(schedule, steps, a, from)}
    end
  end

  defp suggestions(schedule, steps, availability, from) do
    faster =
      for pace <- faster_paces(availability.pace),
          {:ok, s} <- [build(steps, %{availability | pace: pace}, from)],
          Date.compare(s.finish_on, availability.deadline) != :gt,
          do: {:switch_pace, pace, s.finish_on}

    faster ++
      drop_recommended(steps, availability, from) ++ [{:extend_deadline, schedule.finish_on}]
  end

  # Offered whenever recommended work is pending, with the finish date it
  # leads to, so the learner can see whether dropping is enough on its own.
  defp drop_recommended(steps, availability, from) do
    {recommended, kept} = Enum.split_with(steps, &(&1.importance == :recommended))

    case Step.pending_minutes(recommended) do
      0 ->
        []

      saved ->
        {:ok, without} = build(kept, availability, from)
        [{:drop_recommended, saved, without.finish_on}]
    end
  end

  defp faster_paces(pace) do
    mult = Map.fetch!(@multipliers, pace)
    Enum.filter(@paces, &(Map.fetch!(@multipliers, &1) > mult))
  end
end
