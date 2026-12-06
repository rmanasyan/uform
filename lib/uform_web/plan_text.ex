defmodule UformWeb.PlanText do
  @moduledoc """
  Plan-specific text and small derivations for the screens: skill names and
  origins, the reasons a skill is in the plan or skipped, the selected
  schedule and finish date, today's session, replan messages and the
  exports' readings. Pure;
  durations, dates and levels are formatted by `UformWeb.Format`.
  """

  alias Uform.Paths.{LearningPath, PathStep, Progress}
  alias Uform.Planning.{Availability, Estimator, Schedule, Scheduler, Step}
  alias Uform.Skills.Graph
  alias UformWeb.Format

  @type reason ::
          :goal
          | {:prerequisite_of, String.t()}
          | %{String.t() => String.t()}

  @doc """
  Maps every skill key of the graph to its name.

  ## Examples

      iex> graph = Uform.Skills.Graph.new(Uform.Skills.Catalog.dev())
      iex> UformWeb.PlanText.names(graph)["elixir"]
      "Elixir"
  """
  @spec names(Graph.t()) :: %{String.t() => String.t()}
  def names(%Graph{skills: skills}), do: Map.new(skills, fn {key, skill} -> {key, skill.name} end)

  @doc """
  Maps every skill key of the graph to its origin (`:kit`, `:added`, `:user`
  or `:ai`), for `UformWeb.UformComponents.origin_tag/1`.

  ## Examples

      iex> graph = Uform.Skills.Graph.new(Uform.Skills.Catalog.dev())
      iex> origins = UformWeb.PlanText.origins(graph)
      iex> {origins["reactjs"], origins["elixir"]}
      {:kit, :added}
  """
  @spec origins(Graph.t()) :: %{String.t() => atom()}
  def origins(%Graph{skills: skills}),
    do: Map.new(skills, fn {key, skill} -> {key, skill.origin} end)

  @doc """
  The name of `key`, or the key itself when it is unknown.

  ## Examples

      iex> UformWeb.PlanText.skill_name(%{"ecto" => "Ecto"}, "ecto")
      "Ecto"

      iex> UformWeb.PlanText.skill_name(%{}, "u-zig")
      "u-zig"
  """
  @spec skill_name(%{String.t() => String.t()}, String.t()) :: String.t()
  def skill_name(names, key), do: Map.get(names, key, key)

  @doc """
  Up to `limit` `{key, name}` pairs from `names` whose name contains `query`,
  ignoring case and surrounding spaces, leaving out the keys in `exclude`.
  Names that start with the query come first, then shorter names, then the
  rest alphabetically. A blank query matches nothing.

  ## Examples

      iex> names = %{"elixir" => "Elixir", "ecto" => "Ecto", "exunit" => "ExUnit", "u-nx" => "Nx for Elixir"}
      iex> UformWeb.PlanText.search_skills(names, "elix", [])
      [{"elixir", "Elixir"}, {"u-nx", "Nx for Elixir"}]
      iex> UformWeb.PlanText.search_skills(names, " E ", ["ecto"], 2)
      [{"elixir", "Elixir"}, {"exunit", "ExUnit"}]
      iex> UformWeb.PlanText.search_skills(names, "  ", [])
      []
  """
  @spec search_skills(%{String.t() => String.t()}, String.t(), [String.t()], pos_integer()) ::
          [{String.t(), String.t()}]
  def search_skills(names, query, exclude, limit \\ 8) when is_binary(query) do
    case query |> String.trim() |> String.downcase() do
      "" ->
        []

      needle ->
        exclude = MapSet.new(exclude)

        names
        |> Enum.filter(fn {key, name} ->
          key not in exclude and String.contains?(String.downcase(name), needle)
        end)
        |> Enum.sort_by(fn {_key, name} ->
          {not String.starts_with?(String.downcase(name), needle), String.length(name), name}
        end)
        |> Enum.take(limit)
    end
  end

  @doc """
  Why a skill is in the plan: the goal first (`"Goal requires it"`, or
  `"Recommended for this goal"` when `importance` is `:recommended`), then
  one line naming every skill it is a prerequisite of. Reasons are core
  reasons or the stored maps (`%{"kind" => "goal"}`).

  ## Examples

      iex> names = %{"ecto" => "Ecto", "otp" => "OTP", "phoenix" => "Phoenix"}
      iex> reasons = [{:prerequisite_of, "ecto"}, :goal, {:prerequisite_of, "phoenix"}, {:prerequisite_of, "otp"}]
      iex> UformWeb.PlanText.reasons(reasons, names)
      ["Goal requires it", "Needed for Ecto, Phoenix and OTP"]

      iex> UformWeb.PlanText.reasons([%{"kind" => "goal"}], %{}, :recommended)
      ["Recommended for this goal"]

      iex> UformWeb.PlanText.reasons([%{"kind" => "prerequisite_of", "key" => "ecto"}], %{"ecto" => "Ecto"})
      ["Needed for Ecto"]
  """
  @spec reasons([reason()], %{String.t() => String.t()}, :core | :recommended) :: [String.t()]
  def reasons(reasons, names, importance \\ :core) do
    reasons = Enum.map(reasons, &normalize/1)

    goal =
      cond do
        :goal not in reasons -> []
        importance == :recommended -> ["Recommended for this goal"]
        true -> ["Goal requires it"]
      end

    needed =
      case for({:prerequisite_of, key} <- reasons, do: skill_name(names, key)) do
        [] -> []
        targets -> ["Needed for " <> join(targets)]
      end

    goal ++ needed
  end

  defp normalize(%{"kind" => "goal"}), do: :goal
  defp normalize(%{"kind" => "prerequisite_of", "key" => key}), do: {:prerequisite_of, key}
  defp normalize(reason), do: reason

  @doc """
  Joins names into a phrase: "A", "A and B", "A, B and C".

  ## Examples

      iex> UformWeb.PlanText.join(["Ecto"])
      "Ecto"
      iex> UformWeb.PlanText.join(["Ecto", "OTP", "Phoenix"])
      "Ecto, OTP and Phoenix"
      iex> UformWeb.PlanText.join([])
      ""
  """
  @spec join([String.t()]) :: String.t()
  def join([]), do: ""
  def join([name]), do: name
  def join(names), do: Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)

  @doc """
  Why a step is skipped: the transfer that leaves less than
  `Uform.Planning.Estimator.skip_below_minutes/0` to study, or that it is
  that small anyway; a stored step the learner skipped (it kept its
  position) says so instead. Takes a core `Uform.Planning.Step` or a stored
  `Uform.Paths.PathStep`. The sentence is `skipped_reason_parts/2` joined.
  """
  @spec skipped_reason(Step.t() | PathStep.t(), %{String.t() => String.t()}) :: String.t()
  def skipped_reason(step, names) do
    case skipped_reason_parts(step, names) do
      {:transfer, discount, from, rest} -> "#{Format.discount(discount)} from #{from}#{rest}"
      {:text, text} -> text
    end
  end

  @doc """
  `skipped_reason/2` in parts, so a screen can colour a transfer (the
  saving in cool, the skill in amber) without parsing the sentence:
  `{:transfer, discount, skill name, the rest}` or `{:text, sentence}`.

  ## Examples

      iex> step = %Uform.Planning.Step{key: "liveview", name: "LiveView", from: 0, to: 2, minutes: 10, base_minutes: 40, importance: :core, discount: 0.5, transfer_from: "reactjs"}
      iex> UformWeb.PlanText.skipped_reason_parts(step, %{"reactjs" => "React.js"})
      {:transfer, 0.5, "React.js", " leaves under 30\u00A0min."}
      iex> UformWeb.PlanText.skipped_reason_parts(%{step | discount: 0.0}, %{})
      {:text, "Under 30\u00A0min of study, so uform skips it."}
  """
  @spec skipped_reason_parts(Step.t() | PathStep.t(), %{String.t() => String.t()}) ::
          {:transfer, float(), String.t(), String.t()} | {:text, String.t()}
  def skipped_reason_parts(%PathStep{status: :skipped, position: position}, _names)
      when is_integer(position),
      do: {:text, "You skipped it."}

  def skipped_reason_parts(%{discount: discount, transfer_from: from}, names)
      when is_binary(from) and discount > 0,
      do: {:transfer, discount, skill_name(names, from), " leaves under #{skip_below()}."}

  def skipped_reason_parts(_step, _names),
    do: {:text, "Under #{skip_below()} of study, so uform skips it."}

  @doc """
  The lede of a list of skipped stored steps, true for the steps it holds:
  the learner's own skips (which Restore can undo, `PathStep.settled?/1`)
  and the planner's, which come to under its threshold.
  """
  @spec skipped_lede([PathStep.t()]) :: String.t()
  def skipped_lede(steps) do
    case Enum.split_with(steps, &PathStep.settled?/1) do
      {_yours, []} -> "You skipped these. Restore one to plan it again."
      {[], _planners} -> "Each comes to under #{skip_below()} of study, so uform leaves it out."
      _both -> "You skipped some; the rest come to under #{skip_below()} of study."
    end
  end

  # "30 min" with a no-break space, so the unit never wraps away from its figure
  defp skip_below,
    do: Estimator.skip_below_minutes() |> Format.duration() |> String.replace(" ", "\u00A0")

  @doc """
  The factor years of experience scale a list's estimates by, said once
  for the list (it is the same for every step): the first step's factor
  other than 1.0, or `nil`. Steps without one (`nil`) are passed over.

  ## Examples

      iex> UformWeb.PlanText.experience_factor([nil, %{experience_factor: 0.9}])
      0.9
      iex> UformWeb.PlanText.experience_factor([%{experience_factor: 1.0}])
      nil
  """
  @spec experience_factor([%{experience_factor: float()} | nil]) :: float() | nil
  def experience_factor(steps) when is_list(steps) do
    Enum.find_value(steps, fn
      %{experience_factor: factor} when is_number(factor) and factor != 1.0 -> factor
      _other -> nil
    end)
  end

  @doc """
  The flash after a change that replanned: `done` plus what happened to the
  path, given the version before (`nil` when there was none) and after.

  ## Examples

      iex> UformWeb.PlanText.replanned("Saved", 2, 2)
      "Saved."
      iex> UformWeb.PlanText.replanned("Saved", nil, 1)
      "Saved. Your path is ready."
      iex> UformWeb.PlanText.replanned("Removed SQL", 1, 2)
      "Removed SQL. Path updated to version 2."
  """
  @spec replanned(String.t(), pos_integer() | nil, pos_integer()) :: String.t()
  def replanned(done, version, version), do: done <> "."
  def replanned(done, nil, _version), do: done <> ". Your path is ready."
  def replanned(done, _before, version), do: "#{done}. Path updated to version #{version}."

  @doc """
  What a replan changed, in one or two sentences built from its stored `diff`,
  for when the coach can't explain it. `names` maps skill keys to names. A
  skill whose target level changed is raised or lowered, not added and
  dropped (`Uform.Paths.LearningPath.level_changes/1`). A version that changed
  only the week says so; the second sentence gives the change in study time
  and finish date.

  ## Examples

      iex> diff = %{"added" => [%{"key" => "docker", "to" => 2}], "removed" => [], "moved" => [], "delta_minutes" => 60, "delta_finish_days" => 0}
      iex> UformWeb.PlanText.replan_sentences(diff, %{"docker" => "Docker"})
      ["This version adds Docker.", "That's 1\u00A0h more study, and the finish date stays the same."]
  """
  @spec replan_sentences(map(), %{String.t() => String.t()}) :: [String.t()]
  def replan_sentences(diff, names) do
    %{changed: changed, added: added, removed: removed} = LearningPath.level_changes(diff)
    {raised, lowered} = Enum.split_with(changed, &(&1["to"] > &1["from"]))
    moved = List.wrap(diff["moved"])
    minutes = diff["delta_minutes"]
    days = diff["delta_finish_days"]

    changes =
      Enum.reject(
        [
          added != [] && "adds " <> join(diff_names(added, names)),
          raised != [] && "raises " <> join(level_targets(raised, names)),
          lowered != [] && "lowers " <> join(level_targets(lowered, names)),
          removed != [] && "drops " <> join(diff_names(removed, names)),
          moved != [] && "reorders #{Format.count(length(moved), "step")}"
        ],
        &(&1 == false)
      )

    cond do
      changes != [] ->
        ["This version #{join(changes)}." | change_sentence(minutes, days)]

      diff["budget_changed"] == true ->
        ["Same steps. Your week changed, so the dates moved."]

      true ->
        ["Same steps in the same order." | change_sentence(minutes, days)]
    end
  end

  # A number joined to its unit with a no-break space, so a line never ends
  # between "7.2" and "h".
  defp tight(text), do: String.replace(text, " ", "\u00A0")

  @doc """
  The study time and finish change of a stored `diff` as the app words them
  (`%{study: "−7.2 h", finish: "11 days sooner"}`), for the coach's prompt. A
  figure that didn't change is `nil`.

  ## Examples

      iex> UformWeb.PlanText.replan_figures(%{"delta_minutes" => -90, "delta_finish_days" => -2})
      %{study: "−1.5 h", finish: "2 days sooner"}
      iex> UformWeb.PlanText.replan_figures(%{"delta_minutes" => 0, "delta_finish_days" => 0})
      %{study: nil, finish: nil}
  """
  @spec replan_figures(map()) :: %{study: String.t() | nil, finish: String.t() | nil}
  def replan_figures(diff) do
    minutes = diff["delta_minutes"]
    days = diff["delta_finish_days"]

    %{
      study: if(is_integer(minutes) and minutes != 0, do: Format.signed_duration(minutes)),
      finish: if(is_integer(days) and days != 0, do: Format.days_shift(days))
    }
  end

  defp diff_names(items, names),
    do: for(%{"key" => key} <- List.wrap(items), do: skill_name(names, key))

  defp level_targets(changed, names) do
    for %{"key" => key, "to" => to} <- changed,
        do: "#{skill_name(names, key)} to #{Format.level_name(to)}"
  end

  defp change_sentence(minutes, days) do
    case {study_phrase(minutes), finish_phrase(days)} do
      {nil, nil} -> []
      {nil, finish} -> ["The #{finish}."]
      {study, nil} -> ["That's #{study}."]
      {study, finish} -> ["That's #{study}, and the #{finish}."]
    end
  end

  defp study_phrase(minutes) when is_integer(minutes) and minutes > 0,
    do: "#{tight(Format.duration(minutes))} more study"

  defp study_phrase(minutes) when is_integer(minutes) and minutes < 0,
    do: "#{tight(Format.duration(-minutes))} less study"

  defp study_phrase(_none), do: nil

  defp finish_phrase(days) do
    case Format.days_shift_parts(days) do
      {:days, count, direction} -> "finish moves #{tight(count)} #{direction}"
      {:text, "same finish date"} -> "finish date stays the same"
      {:text, _none} -> nil
    end
  end

  @doc """
  The schedule at the selected pace (the headline one), or `nil` when there
  is no study time.
  """
  @spec selected_schedule(Progress.t()) :: Schedule.t() | nil
  def selected_schedule(%Progress{paces: paces, selected: selected}),
    do: schedule_at(paces, selected)

  @doc """
  The schedule at `pace` among `paces` (`t:Uform.Planning.Scheduler.paces/0`,
  as a plan outcome holds them), or `nil` when there is no study time.
  """
  @spec schedule_at(Scheduler.paces(), Availability.pace()) :: Schedule.t() | nil
  def schedule_at(paces, pace) do
    case Map.fetch!(paces, pace) do
      {:ok, %Schedule{} = schedule} -> schedule
      {:error, :no_study_time} -> nil
    end
  end

  @doc "The finish date at the selected pace, or `nil` when there is no study time."
  @spec finish_on(Progress.t()) :: Date.t() | nil
  def finish_on(%Progress{} = progress) do
    case selected_schedule(progress) do
      %Schedule{finish_on: finish_on} -> finish_on
      nil -> nil
    end
  end

  @doc """
  The calendar export's reading: the selected schedule's study days, from
  the first to the last ("110 study days, Mon 7 Dec to Fri 7 May 2027"), or
  "No study days scheduled" when it holds none. A date never breaks across
  lines (its spaces are no-break spaces).
  """
  @spec calendar_reading(Progress.t(), Date.t()) :: String.t()
  def calendar_reading(%Progress{} = progress, %Date{} = today) do
    case study_days(progress) do
      [] ->
        "No study days scheduled"

      [day] ->
        "1 study day, #{tight(Format.date(day, today))}"

      [first | _] = days ->
        "#{Format.count(length(days), "study day")}, " <>
          "#{tight(Format.date(first, today))} to #{tight(Format.date(List.last(days), today))}"
    end
  end

  @doc "The checklist export's reading: \"10 steps, 2 done\"."
  @spec checklist_reading(Progress.t()) :: String.t()
  def checklist_reading(%Progress{step_count: count, done_count: done}),
    do: "#{Format.count(count, "step")}, #{done} done"

  # The distinct dates the selected schedule studies on, in order.
  defp study_days(progress) do
    case selected_schedule(progress) do
      %Schedule{sessions: sessions} ->
        sessions |> Enum.map(& &1.date) |> Enum.uniq() |> Enum.sort(Date)

      nil ->
        []
    end
  end

  @doc """
  Today's session: the minutes scheduled on `today`, else the date of the
  first session, else `:none`.

  ## Examples

      iex> schedule = %Uform.Planning.Schedule{sessions: [%{date: ~D[2026-12-07], step_key: "elixir", minutes: 20}], finish_on: ~D[2026-12-07], total_minutes: 20, daily_minutes: 20, pace: :steady}
      iex> UformWeb.PlanText.today_session(schedule, ~D[2026-12-05])
      {:next, ~D[2026-12-07]}
      iex> UformWeb.PlanText.today_session(schedule, ~D[2026-12-07])
      {:today, 20}
  """
  @spec today_session(Schedule.t(), Date.t()) ::
          {:today, pos_integer()} | {:next, Date.t()} | :none
  def today_session(%Schedule{sessions: sessions}, %Date{} = today) do
    case {Enum.filter(sessions, &(&1.date == today)), sessions} do
      {[], [first | _]} -> {:next, first.date}
      {[], []} -> :none
      {todays, _sessions} -> {:today, Enum.sum_by(todays, & &1.minutes)}
    end
  end

  @doc """
  Today's session with the minutes already `logged` today:
  `{:today, total, left}`, else `today_session/2`'s `{:next, date}` or
  `:none`.

  The schedule is recomputed from the remaining work, so logging shrinks
  what it holds for today only near the end of the path. The day's `total`
  is therefore what the schedule holds plus what was logged, capped at the
  day's `daily_minutes`; `left` is `total - logged`, never below zero.

  ## Examples

      iex> schedule = %Uform.Planning.Schedule{sessions: [%{date: ~D[2026-12-07], step_key: "elixir", minutes: 20}, %{date: ~D[2026-12-07], step_key: "elixir", minutes: 20}], finish_on: ~D[2026-12-07], total_minutes: 40, daily_minutes: 40, pace: :steady}
      iex> UformWeb.PlanText.today_progress(schedule, ~D[2026-12-07], 15)
      {:today, 40, 25}
  """
  @spec today_progress(Schedule.t(), Date.t(), non_neg_integer()) ::
          {:today, pos_integer(), non_neg_integer()} | {:next, Date.t()} | :none
  def today_progress(%Schedule{} = schedule, %Date{} = today, logged)
      when is_integer(logged) and logged >= 0 do
    case today_session(schedule, today) do
      {:today, planned} ->
        total = min(schedule.daily_minutes, planned + logged)
        {:today, total, max(total - logged, 0)}

      other ->
        other
    end
  end
end
