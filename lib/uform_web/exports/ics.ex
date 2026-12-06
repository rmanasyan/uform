defmodule UformWeb.Exports.Ics do
  @moduledoc """
  The learner's plan as an iCalendar (RFC 5545) feed: one event per
  scheduled study session, at the profile's selected pace.

  Pure: no Repo, no endpoint. Sessions on one day run back to back from
  `:start`, in floating time (the learner's own clock). Text is escaped and
  lines are folded at 75 octets on UTF-8 boundaries, so a name with commas,
  semicolons, newlines or emoji still imports.
  """

  alias Uform.Paths.Progress
  alias Uform.Planning.Schedule
  alias UformWeb.PlanText

  @max_octets 75

  @doc """
  Renders `progress` as a calendar.

  Options: `:start` (a `Time`, default 08:30), `:stamp` (the `DTSTAMP`, a
  `DateTime`, default now) and `:url` (the absolute `/today` link put in each
  description). A plan without study time gives a calendar with no events.
  """
  @spec from_progress(Progress.t(), keyword()) :: String.t()
  def from_progress(%Progress{} = progress, opts \\ []) do
    start = Keyword.get(opts, :start, ~T[08:30:00])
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

  defp events(sessions, names, start, ctx) do
    sessions
    |> Enum.group_by(& &1.date)
    |> Enum.sort_by(fn {date, _} -> Date.to_gregorian_days(date) end)
    |> Enum.flat_map(fn {date, day} ->
      {events, _at} =
        day
        |> Enum.with_index()
        |> Enum.map_reduce(NaiveDateTime.new!(date, start), fn {session, n}, from ->
          to = NaiveDateTime.add(from, session.minutes * 60)
          name = Map.get(names, session.step_key, session.step_key)
          {event(ctx, date, n, session, name, {from, to}), to}
        end)

      List.flatten(events)
    end)
  end

  defp event(ctx, date, n, session, name, {from, to}) do
    [
      "BEGIN:VEVENT",
      "UID:uform-#{ctx.profile_id}-#{Calendar.strftime(date, "%Y%m%d")}-#{n}@uform.mnsn.pro",
      "DTSTAMP:#{ctx.stamp}",
      "DTSTART:#{format_local(from)}",
      "DTEND:#{format_local(to)}",
      "SUMMARY:" <> escape("#{name} (uform)"),
      "DESCRIPTION:" <> escape(description(session.minutes, name, ctx.url)),
      "END:VEVENT"
    ]
  end

  defp description(minutes, name, nil), do: "#{minutes} min on #{name}."
  defp description(minutes, name, url), do: "#{minutes} min on #{name}. Open #{url}"

  defp format_stamp(%DateTime{} = stamp),
    do: stamp |> DateTime.shift_zone!("Etc/UTC") |> Calendar.strftime("%Y%m%dT%H%M%SZ")

  defp format_local(%NaiveDateTime{} = at), do: Calendar.strftime(at, "%Y%m%dT%H%M%S")

  @doc false
  @spec escape(String.t()) :: String.t()
  def escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace(";", "\;")
    |> String.replace(",", "\\,")
    |> String.replace(["\r\n", "\r", "\n"], "\\n")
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
