defmodule UformWeb.ReadinessCheck do
  @moduledoc """
  The readiness check on Today as a value: the step it was opened on, its
  phase, the learner's drafts and answers, and what the coach gave. Pure:
  each transition takes a check and returns the next, and `UformWeb.TodayLive`
  does the socket work (the async calls, the focus events, the assigns).

  `phase` is one of:

    * `:asking`: the questions are loading;
    * `:answering`: the questions are shown with the learner's drafts;
    * `:grading`: the answers are being graded, the form read-only;
    * `:graded`: the grade is shown (or, when grading failed, a fallback
      result with the answers beside what to look for);
    * `:self_check`: the questions failed and a self-check list stands in.

  `open?` is false while the sheet is hidden: a check kept that way reopens
  as it was. `retrying` is true while Ask again runs on a fallback, which
  stays on screen until the retry answers, so a second press does nothing.
  `error` flags the one answer that needs fixing before a grade is asked.
  """

  alias Uform.Coach
  alias Uform.Coach.{Readiness, ReadinessGrade, Result}
  alias UformWeb.Format

  @type phase :: :asking | :answering | :grading | :graded | :self_check

  @typedoc "Why the answers can't be graded yet, on the field to fix."
  @type error :: %{kind: :blank | :long, field: pos_integer(), message: String.t()}

  @typedoc "Where focus goes: the `\"focus\"` event's payload."
  @type focus :: %{required(:to) => String.t(), optional(:end) => true}

  @enforce_keys [:step_id]
  defstruct [
    :step_id,
    open?: true,
    phase: :asking,
    retrying: false,
    result: nil,
    questions: nil,
    self_check: nil,
    drafts: [],
    answers: nil,
    grade: nil,
    error: nil
  ]

  @type t :: %__MODULE__{
          step_id: Ecto.UUID.t(),
          open?: boolean(),
          phase: phase(),
          retrying: boolean(),
          result: Result.t() | nil,
          questions: Readiness.t() | nil,
          self_check: [String.t()] | nil,
          drafts: [String.t()],
          answers: [String.t()] | nil,
          grade: Result.t() | nil,
          error: error() | nil
        }

  @doc "A check just opened on `step_id`: asking, with a blank draft per question."
  @spec new(Ecto.UUID.t()) :: t()
  def new(step_id),
    do: %__MODULE__{step_id: step_id, drafts: List.duplicate("", Readiness.count())}

  @doc "The check shown again, as it was hidden."
  @spec reopen(t()) :: t()
  def reopen(%__MODULE__{} = check), do: %{check | open?: true}

  @doc """
  Takes the questions call's result, while asking or while Ask again runs on
  the self-check; at any other time it is `:stale`. An AI result moves to
  `:answering`, a fallback to `:self_check`. A result that lands while the
  sheet is hidden is settled as if it had landed before the sheet closed
  (`hide/1`), which can end the check (`nil`).

  It comes with where focus goes: nowhere while hidden, or when a retry
  failed again (focus stays on Ask again).
  """
  @spec questions_arrived(t(), Result.t()) :: {:ok, t() | nil, focus() | nil} | :stale
  def questions_arrived(%__MODULE__{phase: phase, retrying: retrying} = check, %Result{} = result)
      when phase == :asking or (phase == :self_check and retrying) do
    next =
      case result do
        %Result{status: :ai, value: %Readiness{} = questions} ->
          %{check | phase: :answering, result: result, questions: questions}

        %Result{status: :fallback, value: lines} ->
          %{check | phase: :self_check, result: result, self_check: lines}
      end

    settled = settle_closed(%{next | retrying: false})
    {:ok, settled, arrival_focus(phase, result, settled)}
  end

  def questions_arrived(%__MODULE__{}, %Result{}), do: :stale

  @doc """
  Takes the grading call's result, while grading or while Ask again runs on
  a failed grade; at any other time it is `:stale`. Settled and focused as
  `questions_arrived/2` is.
  """
  @spec grade_arrived(t(), Result.t()) :: {:ok, t(), focus() | nil} | :stale
  def grade_arrived(%__MODULE__{phase: phase, retrying: retrying} = check, %Result{} = result)
      when phase == :grading or (phase == :graded and retrying) do
    settled = settle_closed(%{check | phase: :graded, grade: result, retrying: false})
    {:ok, settled, arrival_focus(phase, result, settled)}
  end

  def grade_arrived(%__MODULE__{}, %Result{}), do: :stale

  @doc """
  What hiding the sheet leaves: nothing after failed questions (so the next
  press asks again), the answers form after a failed grade, else the check
  as it is, hidden.
  """
  @spec hide(t()) :: t() | nil
  def hide(%__MODULE__{phase: :self_check}), do: nil

  def hide(%__MODULE__{phase: :graded, grade: %Result{status: :fallback}} = check),
    do: %{check | open?: false, phase: :answering, grade: nil, answers: nil, retrying: false}

  def hide(%__MODULE__{} = check), do: %{check | open?: false}

  @doc "The learner's drafts as typed. A corrected answer stops being flagged."
  @spec edit(t(), [String.t()]) :: t()
  def edit(%__MODULE__{} = check, drafts) when is_list(drafts),
    do: settle_error(%{check | drafts: drafts})

  @doc """
  Submits the drafts. Answers `Uform.Coach.check_answers/1` accepts move the
  check to `:grading` and come back trimmed, for the grading call; otherwise
  the check flags one answer: the first that is too long, else the first
  (none was written).
  """
  @spec submit(t(), [String.t()]) :: {:ok, t(), [String.t()]} | {:error, t()}
  def submit(%__MODULE__{} = check, drafts) when is_list(drafts) do
    check = %{check | drafts: drafts}

    case Coach.check_answers(drafts) do
      {:ok, answers} -> {:ok, %{check | phase: :grading, answers: answers, error: nil}, answers}
      {:error, :bad_answers} -> {:error, %{check | error: answers_error(drafts)}}
    end
  end

  @doc """
  Ask again on a fallback: the questions again after a self-check, or the
  same answers graded again after a failed grade. `:ignore` when there is no
  fallback to retry, or a retry is already running.
  """
  @spec retry(t()) :: {:questions, t()} | {:grade, t(), [String.t()]} | :ignore
  def retry(%__MODULE__{phase: :self_check, retrying: false} = check),
    do: {:questions, %{check | retrying: true}}

  def retry(
        %__MODULE__{
          phase: :graded,
          retrying: false,
          grade: %Result{status: :fallback},
          answers: answers
        } = check
      ),
      do: {:grade, %{check | retrying: true}, answers}

  def retry(%__MODULE__{}), do: :ignore

  @doc """
  Where focus goes in an open check, onto what its phase leaves to do: the
  loading region (so Tab never reaches the page behind the sheet), the end of
  the first answer, the busy submit button, or a result's lead action. Mark
  done takes focus only after a pass, so Enter never completes a step without
  evidence. `nil` for a hidden check or none.
  """
  @spec focus(t() | nil) :: focus() | nil
  def focus(%__MODULE__{open?: true} = check), do: focus_target(check)
  def focus(_hidden_or_none), do: nil

  defp focus_target(%{phase: :asking}), do: %{to: "#readiness-loading"}
  defp focus_target(%{phase: :answering}), do: %{to: "#answer-1", end: true}
  defp focus_target(%{phase: :grading}), do: %{to: "#submit-answers"}
  defp focus_target(%{phase: :self_check}), do: %{to: "#readiness-fallback"}

  defp focus_target(%{phase: :graded, grade: %Result{status: :fallback}}),
    do: %{to: "#readiness-fallback"}

  defp focus_target(%{phase: :graded, grade: result}),
    do: %{to: if(pass?(result), do: "#readiness-mark-done", else: "#readiness-keep-studying")}

  defp pass?(%Result{status: :ai, value: %ReadinessGrade{pass: pass}}), do: pass
  defp pass?(%Result{}), do: false

  # A retry that fails again keeps focus where it was, on Ask again.
  defp arrival_focus(phase, %Result{status: :fallback}, _check)
       when phase in [:self_check, :graded],
       do: nil

  defp arrival_focus(_phase, _result, check), do: focus(check)

  # A result that lands while the sheet is hidden is settled as if it hid then.
  defp settle_closed(%__MODULE__{open?: true} = check), do: check
  defp settle_closed(%__MODULE__{} = check), do: hide(check)

  defp settle_error(%__MODULE__{error: nil} = check), do: check

  defp settle_error(%__MODULE__{error: %{kind: kind, field: n}, drafts: drafts} = check) do
    fixed? =
      case kind do
        :blank -> Enum.any?(drafts, &(String.trim(&1) != ""))
        :long -> length_of(Enum.at(drafts, n - 1, "")) <= Coach.max_answer_chars()
      end

    if fixed?, do: %{check | error: nil}, else: check
  end

  # One message per cause, on the field that needs the fix.
  defp answers_error(drafts) do
    max = Coach.max_answer_chars()

    case Enum.find_index(drafts, &(length_of(&1) > max)) do
      nil ->
        %{kind: :blank, field: 1, message: "Answer at least one question."}

      index ->
        count = drafts |> Enum.at(index) |> length_of()

        %{
          kind: :long,
          field: index + 1,
          message:
            "Answer #{index + 1} is #{Format.thousands(count)} characters; keep it to " <>
              "#{Format.thousands(max)} or fewer."
        }
    end
  end

  defp length_of(text), do: text |> String.trim() |> String.length()
end
