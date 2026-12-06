defmodule UformWeb.PageHTML do
  @moduledoc """
  The landing page, rendered by `UformWeb.PageController`. Everything it
  shows of the product is the demo persona's real plan, shaped by
  `Uform.Demo.landing/1`: the hero's slice of the path and the four panels
  below it. This module only presents it.

  See the `page_html` directory for the templates.
  """
  use UformWeb, :html

  alias Uform.Planning.Step
  alias UformWeb.PlanText

  embed_templates "page_html/*"

  # The week's days, ISO 1..7, each with whether it is the day drawn as missed.
  defp week_days(%{missed: %{on: on}}),
    do: for(day <- 1..7, do: {day, day == Date.day_of_week(on)})

  defp week_days(_week), do: for(day <- 1..7, do: {day, false})

  # A day tile's plain copy: "Tue: 3 sessions", "Mon, missed" (its sessions
  # aren't studied), "Sat".
  defp day_copy(week, day, missed?) do
    cond do
      missed? ->
        Format.weekday(day) <> ", missed"

      day in week.study_days ->
        "#{Format.weekday(day)}: #{Format.count(week.sessions, "session")}"

      true ->
        Format.weekday(day)
    end
  end

  attr :missed, :map,
    required: true,
    doc: "`%{on: date, finish_on: date, shift_days: n}` from Demo.landing/1"

  # "Miss Monday and you finish 1 day later.": the planner's own shift, its
  # count a reading.
  defp missed_line(assigns) do
    assigns =
      assign(assigns,
        day: Calendar.strftime(assigns.missed.on, "%A"),
        shift: Format.days_shift_parts(assigns.missed.shift_days)
      )

    ~H"""
    <%= case @shift do %>
      <% {:days, count, direction} -> %>
        Miss {@day} and you finish <.reading text={count} class="text-ink" /> {direction}.
      <% {:text, _same} -> %>
        Miss a day and the plan moves.
    <% end %>
    """
  end

  attr :week, :map, required: true, doc: "the `week` of Demo.landing/1"
  attr :today, Date, required: true

  # The week's finish as the planner gives it, and with the struck day
  # missed: "Finish Thu 8 Jul 2027, or Fri 9 Jul with Monday missed". The
  # second date drops the year when it is the first's.
  defp finish_line(%{week: week} = assigns) do
    assigns =
      assign(assigns,
        finish: Format.date(week.finish_on, assigns.today),
        missed:
          case week.missed do
            %{finish_on: on_missed, on: day} when on_missed != week.finish_on ->
              %{finish: Format.date(on_missed, week.finish_on), day: Calendar.strftime(day, "%A")}

            _same_or_none ->
              nil
          end
      )

    ~H"""
    <span phx-no-format>Finish <.reading text={@finish} class="text-ink" /><span :if={@missed}>, or <.reading text={@missed.finish} class="text-ink" /> with {@missed.day} missed</span></span>
    """
  end

  # "Needs Elixir and SQL", or nil for a step that needs nothing.
  defp needs(%Step{requires: []}, _names), do: nil

  defp needs(%Step{requires: keys}, names),
    do: "Needs " <> PlanText.join(Enum.map(keys, &PlanText.skill_name(names, &1)))
end
