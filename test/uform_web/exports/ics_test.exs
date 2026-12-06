defmodule UformWeb.Exports.IcsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Paths.{LearningPath, PathStep, Progress}
  alias Uform.Planning.Schedule
  alias UformWeb.Exports.Ics

  @stamp ~U[2026-12-06 12:00:00Z]
  @url "https://uform.mnsn.pro/today"

  defp progress(sessions, name \\ "Elixir", steps \\ []) do
    schedule =
      sessions &&
        %Schedule{
          sessions: sessions,
          finish_on: sessions |> List.last() |> Map.fetch!(:date),
          total_minutes: Enum.sum_by(sessions, & &1.minutes),
          daily_minutes: 60,
          pace: :steady
        }

    %Progress{
      path: %LearningPath{
        profile_id: "p1",
        version: 1,
        steps: [%PathStep{skill_key: "elixir", name: name, position: 1} | steps]
      },
      next_step: nil,
      done_count: 0,
      step_count: 1,
      remaining_minutes: 0,
      paces: %{
        sprint: {:error, :no_study_time},
        steady: if(schedule, do: {:ok, schedule}, else: {:error, :no_study_time}),
        gentle: {:error, :no_study_time}
      },
      selected: :steady,
      missed_this_week: 0,
      logged_today: 0,
      step_remaining: %{}
    }
  end

  defp session(date, minutes, key \\ "elixir"), do: %{date: date, step_key: key, minutes: minutes}
  defp render(progress), do: Ics.from_progress(progress, stamp: @stamp, url: @url)
  defp count(ics, text), do: ics |> String.split(text) |> length() |> Kernel.-(1)

  test "one event per study day, with the calendar headers and CRLF endings" do
    ics =
      render(
        progress([
          session(~D[2026-12-08], 20),
          session(~D[2026-12-08], 20),
          session(~D[2026-12-09], 30)
        ])
      )

    assert count(ics, "BEGIN:VEVENT") == 2

    assert String.starts_with?(
             ics,
             "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//uform//plan//EN\r\n"
           )

    assert ics =~ "CALSCALE:GREGORIAN\r\nMETHOD:PUBLISH\r\nX-WR-CALNAME:uform\r\n"
    assert String.ends_with?(ics, "END:VCALENDAR\r\n")
    refute ics =~ ~r/[^\r]\n/
  end

  test "a 20 minute session starts at 08:30 and describes itself" do
    ics = render(progress([session(~D[2026-12-08], 20)]))

    assert ics =~ "DTSTART:20261208T083000\r\n"
    assert ics =~ "DTEND:20261208T085000\r\n"
    assert ics =~ "DTSTAMP:20261206T120000Z\r\n"
    assert ics =~ "SUMMARY:Elixir (uform)\r\n"
    assert ics =~ "DESCRIPTION:20 min on Elixir. Open https://uform.mnsn.pro/today\r\n"
    assert ics =~ "UID:uform-p1-20261208@uform.mnsn.pro\r\n"
  end

  test "the start option moves the day" do
    ics =
      Ics.from_progress(progress([session(~D[2026-12-08], 20)]),
        start: ~T[18:00:00],
        stamp: @stamp
      )

    assert ics =~ "DTSTART:20261208T180000\r\n"
  end

  test "a day's sessions merge into one event with their minutes summed" do
    ics =
      render(
        progress([
          session(~D[2026-12-08], 20),
          session(~D[2026-12-08], 20),
          session(~D[2026-12-08], 30)
        ])
      )

    assert count(ics, "BEGIN:VEVENT") == 1
    assert ics =~ "DTSTART:20261208T083000\r\n"
    assert ics =~ "DTEND:20261208T094000\r\n"
    assert ics =~ "SUMMARY:Elixir (uform)\r\n"
    assert ics =~ "DESCRIPTION:1.2 h on Elixir. Open https://uform.mnsn.pro/today\r\n"
    assert count(ics, "UID:uform-p1-20261208@") == 1
  end

  test "a day that crosses a step boundary names both, with each one's minutes" do
    actions = %PathStep{skill_key: "github-actions", name: "GitHub Actions", position: 2}

    ics =
      render(
        progress(
          [
            session(~D[2026-12-08], 20),
            session(~D[2026-12-08], 25),
            session(~D[2026-12-08], 15, "github-actions"),
            session(~D[2026-12-09], 20, "github-actions")
          ],
          "Elixir",
          [actions]
        )
      )

    assert count(ics, "BEGIN:VEVENT") == 2
    assert ics =~ "SUMMARY:Elixir and GitHub Actions (uform)\r\n"
    assert ics =~ "DTEND:20261208T093000\r\n"

    assert unfold(ics) =~
             ~S"DESCRIPTION:1 h: Elixir 45 min\, GitHub Actions 15 min. Open https://uform.mnsn.pro/today" <>
               "\r\n"

    assert ics =~ "SUMMARY:GitHub Actions (uform)\r\n"
    assert ics =~ "DESCRIPTION:20 min on GitHub Actions. Open https://uform.mnsn.pro/today\r\n"
  end

  test "UIDs are stable across calls" do
    progress = progress([session(~D[2026-12-08], 20), session(~D[2026-12-09], 20)])
    uids = fn ics -> Regex.scan(~r/^UID:.*$/m, ics) end

    assert uids.(Ics.from_progress(progress, stamp: @stamp)) ==
             uids.(Ics.from_progress(progress, stamp: ~U[2027-01-01 00:00:00Z]))
  end

  test "no schedule gives a calendar with no events" do
    ics = render(progress(nil))

    assert count(ics, "BEGIN:VEVENT") == 0
    assert ics =~ "BEGIN:VCALENDAR"
  end

  test "escapes and folds a hostile name" do
    ics = render(progress([session(~D[2026-12-08], 20)], "A, B; C\\D\nE"))
    assert ics =~ ~S"SUMMARY:A\, B\; C\\D\nE (uform)" <> "\r\n"
  end

  defp unfold(ics), do: String.replace(ics, "\r\n ", "")

  # A real RFC 5545 TEXT unescape: backslash pairs, left to right.
  defp unescape(text) do
    Regex.replace(~r/\\(.)/s, text, fn _, c -> if c == "n", do: "\n", else: c end)
  end

  defp assert_folded_round_trip(ics, field, expected) do
    for line <- String.split(ics, "\r\n") do
      assert byte_size(line) <= 75
      assert String.valid?(line)
    end

    [body] = Regex.run(~r/^#{field}:([^\r\n]*)\r\n/m, unfold(ics), capture: :all_but_first)
    refute body =~ ~r/(?<!\\)(?:\\\\)*[;,]/
    assert unescape(body) == expected
  end

  property "any name stays within 75 octets per line, valid UTF-8, escaped, and round-trips" do
    check all(name <- StreamData.string(:printable, min_length: 1)) do
      ics = render(progress([session(~D[2026-12-08], 20)], name))
      expected = String.replace(name, ["\r\n", "\r"], "\n") <> " (uform)"
      assert_folded_round_trip(ics, "SUMMARY", expected)
    end
  end

  test "a long multi-byte name folds on character boundaries" do
    name = String.duplicate("é", 80)
    ics = render(progress([session(~D[2026-12-08], 20)], name))
    assert_folded_round_trip(ics, "SUMMARY", name <> " (uform)")
  end

  test "an emoji straddling the 75 octet boundary is not split" do
    # "SUMMARY:" is 8 octets; 66 more put the 4 octet emoji across octet 75.
    name = String.duplicate("a", 66) <> "😀" <> String.duplicate("b", 10)
    ics = render(progress([session(~D[2026-12-08], 20)], name))
    assert_folded_round_trip(ics, "SUMMARY", name <> " (uform)")
    assert unfold(ics) =~ "😀"
  end

  test "a long description with the url folds and round-trips" do
    name = String.duplicate("Elixir, OTP; ", 12)
    url = "https://uform.mnsn.pro/today?x=" <> String.duplicate("é", 40)

    ics =
      Ics.from_progress(progress([session(~D[2026-12-08], 20)], name), stamp: @stamp, url: url)

    assert_folded_round_trip(ics, "DESCRIPTION", "20 min on #{name}. Open #{url}")
  end

  test "an event that runs past midnight ends on the next day" do
    ics =
      Ics.from_progress(progress([session(~D[2026-12-08], 20)]),
        start: ~T[23:50:00],
        stamp: @stamp
      )

    assert ics =~ "DTSTART:20261208T235000\r\n"
    assert ics =~ "DTEND:20261209T001000\r\n"
  end

  test "times/0 offers 06:00 to 21:30 every 30 minutes" do
    times = Ics.times()

    assert hd(times) == "06:00"
    assert List.last(times) == "21:30"
    assert length(times) == 32
    assert "08:30" in times
    assert "19:00" in times
    refute "19:15" in times
  end

  test "time/1 keeps an offered time and makes anything else 08:30" do
    assert Ics.time("19:00") == "19:00"
    assert Ics.time("25:99") == "08:30"
    assert Ics.time(["19:00"]) == "08:30"
    assert Ics.time(nil) == "08:30"
  end

  test "start/1 is the time of day an offered time names, else 08:30" do
    assert Ics.start("19:00") == ~T[19:00:00]
    assert Ics.start("06:00") == ~T[06:00:00]
    assert Ics.start("25:99") == ~T[08:30:00]
    assert Ics.start(nil) == ~T[08:30:00]
  end
end
