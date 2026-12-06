defmodule UformWeb.Format do
  @moduledoc """
  Plain-language formatting for durations, dates, levels and paces, so every
  screen says "7.5 h", "Tue 8 Dec" or "working" the same way. Pure.
  """

  @level_names %{0 => "none", 1 => "aware", 2 => "working", 3 => "proficient", 4 => "expert"}

  @level_hints %{
    0 => "Never used it",
    1 => "Know what it is",
    2 => "Build with the docs open",
    3 => "Work independently",
    4 => "Lead or teach it"
  }

  @minus "−"

  @doc """
  A study duration: minutes under an hour, otherwise hours with at most one
  decimal. With `fixed: true` every hour count keeps its decimal ("2.0 h"),
  so a column of readings lines up; minutes stay minutes.

      iex> UformWeb.Format.duration(45)
      "45 min"
      iex> UformWeb.Format.duration(90)
      "1.5 h"
      iex> UformWeb.Format.duration(120)
      "2 h"
      iex> UformWeb.Format.duration(9222)
      "153.7 h"
      iex> UformWeb.Format.duration(120, fixed: true)
      "2.0 h"
      iex> UformWeb.Format.duration(384, fixed: true)
      "6.4 h"
      iex> UformWeb.Format.duration(20, fixed: true)
      "20 min"
  """
  @spec duration(integer(), keyword()) :: String.t()
  def duration(minutes, opts \\ []) do
    {value, unit} = duration_parts(minutes, opts)
    value <> " " <> unit
  end

  @doc """
  A duration as its figure and its unit, as `duration/2` writes them, for a
  reading that sets the unit apart (`UformComponents.reading/1`).

      iex> UformWeb.Format.duration_parts(384)
      {"6.4", "h"}
      iex> UformWeb.Format.duration_parts(45)
      {"45", "min"}
      iex> UformWeb.Format.duration_parts(120, fixed: true)
      {"2.0", "h"}
  """
  @spec duration_parts(integer(), keyword()) :: {String.t(), String.t()}
  def duration_parts(minutes, opts \\ [])

  def duration_parts(minutes, _opts) when is_integer(minutes) and minutes < 60,
    do: {Integer.to_string(minutes), "min"}

  def duration_parts(minutes, opts) when is_integer(minutes),
    do: {hours(minutes, Keyword.get(opts, :fixed, false)), "h"}

  @doc """
  A signed change in study time, with a true minus sign.

      iex> UformWeb.Format.signed_duration(210)
      "+3.5 h"
      iex> UformWeb.Format.signed_duration(-40)
      "−40 min"
      iex> UformWeb.Format.signed_duration(0)
      "no change"
  """
  @spec signed_duration(integer()) :: String.t()
  def signed_duration(0), do: "no change"

  def signed_duration(minutes) do
    {value, unit} = signed_duration_parts(minutes)
    value <> " " <> unit
  end

  @doc """
  A signed, non-zero change in study time as its figure and its unit.

      iex> UformWeb.Format.signed_duration_parts(210)
      {"+3.5", "h"}
      iex> UformWeb.Format.signed_duration_parts(-40)
      {"−40", "min"}
  """
  @spec signed_duration_parts(integer()) :: {String.t(), String.t()}
  def signed_duration_parts(minutes) when is_integer(minutes) and minutes > 0 do
    {value, unit} = duration_parts(minutes)
    {"+" <> value, unit}
  end

  def signed_duration_parts(minutes) when is_integer(minutes) and minutes < 0 do
    {value, unit} = duration_parts(-minutes)
    {@minus <> value, unit}
  end

  # Hours to the tenth; a whole count drops its ".0" unless `fixed`.
  defp hours(minutes, fixed) do
    tenths = round(minutes / 6)

    if rem(tenths, 10) == 0 and not fixed,
      do: Integer.to_string(div(tenths, 10)),
      else: :erlang.float_to_binary(tenths / 10, decimals: 1)
  end

  @doc """
  A transfer discount as a saving.

      iex> UformWeb.Format.discount(0.35)
      "−35%"
      iex> UformWeb.Format.discount(0.0)
      nil
  """
  @spec discount(number() | nil) :: String.t() | nil
  def discount(d) when is_number(d) and d > 0, do: @minus <> "#{round(d * 100)}%"
  def discount(_), do: nil

  @doc """
  A short date; the year shows only when it differs from `today`'s.

      iex> UformWeb.Format.date(~D[2026-12-08], ~D[2026-12-05])
      "Tue 8 Dec"
      iex> UformWeb.Format.date(~D[2027-07-08], ~D[2026-12-05])
      "Thu 8 Jul 2027"
  """
  @spec date(Date.t() | nil, Date.t()) :: String.t()
  def date(nil, _today), do: "not scheduled"

  def date(%Date{} = date, %Date{} = today) do
    format = if date.year == today.year, do: "%a %-d %b", else: "%a %-d %b %Y"
    Calendar.strftime(date, format)
  end

  @doc """
  A long date for page titles.

      iex> UformWeb.Format.long_date(~D[2026-12-08])
      "Tuesday, 8 December"
  """
  @spec long_date(Date.t()) :: String.t()
  def long_date(%Date{} = date), do: Calendar.strftime(date, "%A, %-d %B")

  @doc """
  A shift of the finish date in days.

      iex> UformWeb.Format.days_shift(4)
      "4 days later"
      iex> UformWeb.Format.days_shift(-1)
      "1 day sooner"
      iex> UformWeb.Format.days_shift(0)
      "same finish date"
      iex> UformWeb.Format.days_shift(nil)
      "no finish date"
  """
  @spec days_shift(integer() | nil) :: String.t()
  def days_shift(days) do
    case days_shift_parts(days) do
      {:days, count, direction} -> count <> " " <> direction
      {:text, text} -> text
    end
  end

  @doc """
  `days_shift/1` in parts, so a screen can set the count as a reading: the
  count and its direction, or the words when nothing moved.

      iex> UformWeb.Format.days_shift_parts(-16)
      {:days, "16 days", "sooner"}
      iex> UformWeb.Format.days_shift_parts(0)
      {:text, "same finish date"}
  """
  @spec days_shift_parts(integer() | nil) ::
          {:days, String.t(), String.t()} | {:text, String.t()}
  def days_shift_parts(nil), do: {:text, "no finish date"}
  def days_shift_parts(0), do: {:text, "same finish date"}
  def days_shift_parts(n) when n > 0, do: {:days, days(n), "later"}
  def days_shift_parts(n), do: {:days, days(-n), "sooner"}

  @doc """
  A number of days.

      iex> UformWeb.Format.days(1)
      "1 day"
      iex> UformWeb.Format.days(12)
      "12 days"
  """
  @spec days(non_neg_integer()) :: String.t()
  def days(n), do: count(n, "day")

  @doc """
  A count and its noun, for the nouns the screens count (days, steps,
  skills): `noun/2` gives the noun alone, for a count set as a reading.

      iex> UformWeb.Format.count(1, "step")
      "1 step"
      iex> UformWeb.Format.count(11, "skill")
      "11 skills"
      iex> UformWeb.Format.noun(0, "skill")
      "skills"
  """
  @spec count(integer(), String.t()) :: String.t()
  def count(n, singular) when is_integer(n), do: "#{n} #{noun(n, singular)}"

  @doc """
  A whole number with a comma between each group of three digits.

      iex> UformWeb.Format.thousands(1000)
      "1,000"
      iex> UformWeb.Format.thousands(999)
      "999"
      iex> UformWeb.Format.thousands(1234567)
      "1,234,567"
  """
  @spec thousands(integer()) :: String.t()
  def thousands(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  @doc ~s(The noun for `n` of a regular `singular`: "step" for 1, "steps" otherwise.)
  @spec noun(integer(), String.t()) :: String.t()
  def noun(1, singular), do: singular
  def noun(n, singular) when is_integer(n), do: singular <> "s"

  @doc """
  The word for a skill level (0..4).

      iex> UformWeb.Format.level_name(2)
      "working"
  """
  @spec level_name(0..4) :: String.t()
  def level_name(level), do: Map.fetch!(@level_names, level)

  @doc """
  What a level means in practice, for pickers.

      iex> UformWeb.Format.level_hint(3)
      "Work independently"
  """
  @spec level_hint(0..4) :: String.t()
  def level_hint(level), do: Map.fetch!(@level_hints, level)

  @doc """
  A pace's display name.

      iex> UformWeb.Format.pace(:steady)
      "Steady"
  """
  @spec pace(:sprint | :steady | :gentle) :: String.t()
  def pace(:sprint), do: "Sprint"
  def pace(:steady), do: "Steady"
  def pace(:gentle), do: "Gentle"

  @doc """
  Short weekday names for ISO day numbers.

      iex> UformWeb.Format.weekday(1)
      "Mon"
  """
  @spec weekday(1..7) :: String.t()
  def weekday(day), do: Enum.at(~w(Mon Tue Wed Thu Fri Sat Sun), day - 1)
end
