defmodule UformWeb.Exports.Ics do
  @moduledoc """
  The learner's plan as an iCalendar (RFC 5545) feed: one event per study
  day of the schedule at the profile's selected pace.

  Pure: no Repo, no endpoint. A day's event starts at `:start`, in floating
  time (the learner's own clock), and lasts the day's study minutes; its
  summary names the day's steps ("Elixir and GitHub Actions (uform)") and
  its description gives each one's minutes. Text is escaped and lines are
  folded at 75 octets on UTF-8 boundaries, so a name with commas,
  semicolons, newlines or emoji still imports.
  """

  alias Uform.Paths.Progress
  alias Uform.Planning.Schedule
  alias UformWeb.{Format, PlanText}

  @max_octets 75

  @times for n <- 0..31,
             do: ~T[06:00:00] |> Time.add(n * 30, :minute) |> Calendar.strftime("%H:%M")
  @starts Map.new(@times, &{&1, Time.from_iso8601!(&1 <> ":00")})
  @default_time "08:30"

  @doc "The start times the calendar offers, as `HH:MM`: 06:00 to 21:30 every 30 minutes."
  @spec times() :: [String.t()]
  def times, do: @times

  @doc """
  `at` when the calendar offers it, else 08:30: the one check on an `"at"`
  param, for the download and for Path's time select.
  """
  @spec time(term()) :: String.t()
  def time(at) when at in @times, do: at
  def time(_at), do: @default_time

  @doc "The time of day `time/1` of `at` names, as `from_progress/2`'s `:start`."
  @spec start(term()) :: Time.t()
  def start(at), do: Map.fetch!(@starts, time(at))

  @doc """
  Renders `progress` as a calendar.

  Options: `:start` (a `Time`, default 08:30, see `start/1`), `:stamp` (the
  `DTSTAMP`, a `DateTime`, default now) and `:url` (the absolute `/today`
  link put in each description). A plan without study time gives a
  calendar with no events.
  """
  @spec from_progress(Progress.t(), keyword()) :: String.t()
  def from_progress(%Progress{} = progress, opts \\ []) do
    start = Keyword.get(opts, :start, start(@default_time))
    stamp = opts |> Keyword.get_lazy(:stamp, &DateTime.utc_now/0) |> format_stamp()
    url = Keyword.get(opts, :url)
    names = Map.new(progress.path.steps, &{&1.skill_key, &1.name})

    events =
      case PlanText.selected_schedule(progress) do
        %Schedule{sessions: sessions} ->
          events(sessions, names, start, %{
            profile_id: progress.path.profile_id,
            stamp: stamp,
            url: url
          })

        nil ->
          []
      end

    lines =
      [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//uform//plan//EN",
        "CALSCALE:GREGORIAN",
        "METHOD:PUBLISH",
        "X-WR-CALNAME:uform"
      ] ++ events ++ ["END:VCALENDAR"]

    lines |> Enum.flat_map(&fold/1) |> Enum.map_join(&(&1 <> "\r\n"))
  end

  # One event per study day, in date order.
  defp events(sessions, names, start, ctx) do
    sessions
    |> Enum.group_by(& &1.date)
    |> Enum.sort_by(fn {date, _} -> date end, Date)
    |> Enum.flat_map(fn {date, day} -> event(ctx, date, start, steps(day, names)) end)
  end

  # A day's steps in the order it studies them, each with its minutes.
  defp steps(day, names) do
    for key <- day |> Enum.map(& &1.step_key) |> Enum.uniq() do
      minutes = day |> Enum.filter(&(&1.step_key == key)) |> Enum.sum_by(& &1.minutes)
      {Map.get(names, key, key), minutes}
    end
  end

  defp event(ctx, date, start, steps) do
    minutes = Enum.sum_by(steps, &elem(&1, 1))
    from = NaiveDateTime.new!(date, start)
    to = NaiveDateTime.add(from, minutes * 60)

    [
      "BEGIN:VEVENT",
      "UID:uform-#{ctx.profile_id}-#{Calendar.strftime(date, "%Y%m%d")}@uform.mnsn.pro",
      "DTSTAMP:#{ctx.stamp}",
      "DTSTART:#{format_local(from)}",
      "DTEND:#{format_local(to)}",
      "SUMMARY:" <> escape("#{steps |> Enum.map(&elem(&1, 0)) |> PlanText.join()} (uform)"),
      "DESCRIPTION:" <> escape(description(minutes, steps) <> open(ctx.url)),
      "END:VEVENT"
    ]
  end

  # "45 min on Elixir." for one step; "1 h: Elixir 45 min, GitHub Actions
  # 15 min." when the day crosses into the next.
  defp description(minutes, [{name, _minutes}]), do: "#{Format.duration(minutes)} on #{name}."

  defp description(minutes, steps) do
    parts = Enum.map_join(steps, ", ", fn {name, m} -> "#{name} #{Format.duration(m)}" end)
    "#{Format.duration(minutes)}: #{parts}."
  end

  defp open(nil), do: ""
  defp open(url), do: " Open #{url}"

  defp format_stamp(%DateTime{} = stamp),
    do: stamp |> DateTime.shift_zone!("Etc/UTC") |> Calendar.strftime("%Y%m%dT%H%M%SZ")

  defp format_local(%NaiveDateTime{} = at), do: Calendar.strftime(at, "%Y%m%dT%H%M%S")

  # RFC 5545 TEXT escaping in one pass: \\ \; \, and \n.
  defp escape(text) do
    String.replace(text, ["\\", ";", ",", "\r\n", "\r", "\n"], fn
      "\\" -> "\\\\"
      ";" -> "\\;"
      "," -> "\\,"
      _newline -> "\\n"
    end)
  end

  # Folds a line at 75 octets (the continuation's leading space counts),
  # never inside a UTF-8 character.
  defp fold(line), do: fold(String.codepoints(line), "", 0, @max_octets, [])

  defp fold([], current, _size, _limit, acc), do: Enum.reverse([current | acc])

  defp fold([cp | rest], current, size, limit, acc) do
    octets = byte_size(cp)

    if size + octets > limit do
      fold(rest, " " <> cp, 1 + octets, @max_octets, [current | acc])
    else
      fold(rest, current <> cp, size + octets, limit, acc)
    end
  end
end
