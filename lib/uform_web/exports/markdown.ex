defmodule UformWeb.Exports.Markdown do
  @moduledoc """
  The learner's plan as a Markdown checklist: the goal, one summary line,
  and the steps in path order with their state.

  Pure: no Repo, no endpoint. Names are backslash-escaped so a skill called
  `*Rust* [beta]` stays text.
  """

  alias Uform.Paths.{PathStep, Progress}
  alias UformWeb.{Format, PlanText}

  @doc """
  Renders `progress` as Markdown; dates read relative to `today`.

  Options: `:goal_title` (required; the stored path doesn't load its goal),
  `:deadline` (a `Date` or `nil`, from the live profile) and `:names` (skill
  key to name, default `%{}`, for transfer sources that aren't steps, like a
  known skill; a key not in it takes its step's name, else stays the key).
  """
  @spec from_progress(Progress.t(), Date.t(), keyword()) :: String.t()
  def from_progress(%Progress{path: path} = progress, %Date{} = today, opts) do
    title = Keyword.fetch!(opts, :goal_title)
    deadline = Keyword.get(opts, :deadline)

    names =
      path.steps |> Map.new(&{&1.skill_key, &1.name}) |> Map.merge(Keyword.get(opts, :names, %{}))

    steps =
      path.steps
      |> Enum.filter(&is_integer(&1.position))
      |> Enum.sort_by(& &1.position)
      |> Enum.map(&step_line(&1, names, today))

    Enum.join(
      ["# " <> escape(title), "", summary(progress, today, deadline), "", "## Steps", "" | steps],
      "\n"
    ) <> "\n"
  end

  defp summary(%Progress{path: path} = progress, today, deadline) do
    parts =
      [
        "Version #{path.version}",
        "#{Format.pace(progress.selected)} pace",
        "#{Format.duration(progress.remaining_minutes)} left",
        finish_part(PlanText.finish_on(progress), today),
        deadline && "deadline #{Format.date(deadline, today)}"
      ]

    parts |> Enum.filter(& &1) |> Enum.join(", ") |> Kernel.<>(".")
  end

  defp finish_part(nil, _today), do: nil
  defp finish_part(date, today), do: "finish #{Format.date(date, today)}"

  defp step_line(%PathStep{status: :done} = step, _names, today) do
    done = step.done_at && ", done #{Format.date(DateTime.to_date(step.done_at), today)}"
    "- [x] #{escape(step.name)}#{done}"
  end

  defp step_line(%PathStep{status: :skipped} = step, _names, _today),
    do: "- [x] ~~#{escape(step.name)}~~ skipped"

  defp step_line(%PathStep{} = step, names, _today) do
    "- [ ] #{escape(step.name)}, from #{Format.level_name(step.from_level)} to " <>
      "#{Format.level_name(step.to_level)}, #{Format.duration(step.est_minutes)}" <>
      transfer(step, names)
  end

  defp transfer(%PathStep{discount: discount, transfer_from: from}, names) do
    case Format.discount(discount) do
      nil ->
        ""

      saving ->
        ", " <>
          saving <> if(from, do: " from #{escape(PlanText.skill_name(names, from))}", else: "")
    end
  end

  defp escape(text) do
    text
    |> String.replace(["\r\n", "\r", "\n"], " ")
    |> String.replace(~r/[\\*_\[\]#<>`]/, "\\\\\\0")
  end
end
