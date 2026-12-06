defmodule Uform.Coach do
  @moduledoc """
  The coach: the model-backed helpers, each with a deterministic fallback.

  Every function takes a `Uform.Accounts.Scope` first. A call never raises for
  a model failure: it returns a `Uform.Coach.Result` whose `status` says
  whether the value is the model's (`:ai`) or the fallback's (`:fallback`),
  with the `reason` the model gave nothing usable. All model calls go through
  `Uform.LLM.ask/1` with the user's id on the request.
  """

  alias Uform.Accounts.Scope

  alias Uform.Coach.{
    Fallback,
    GoalInterpretation,
    ReplanExplanation,
    Requests,
    Result,
    TransferNotes
  }

  alias Uform.LLM
  alias Uform.LLM.{Error, Request, Response}
  alias Uform.Paths
  alias Uform.Paths.LearningPath
  alias Uform.Paths.PathStep
  alias Uform.Profiles
  alias Uform.Profiles.Goal
  alias Uform.Skills.Catalog

  @min_goal_chars 3
  @max_goal_chars 500

  @doc """
  Trims the goal text and checks its length: under 3 characters is `:blank`,
  over 500 is `:too_long`. The coach and the goal form both use it, so bad
  text is refused before any call.
  """
  @spec check_goal_text(term()) :: {:ok, String.t()} | {:error, :blank | :too_long}
  def check_goal_text(text) when is_binary(text) do
    trimmed = String.trim(text)

    cond do
      String.length(trimmed) < @min_goal_chars -> {:error, :blank}
      String.length(trimmed) > @max_goal_chars -> {:error, :too_long}
      true -> {:ok, trimmed}
    end
  end

  def check_goal_text(_), do: {:error, :blank}

  @doc """
  Reads a free-text goal into catalog skills. A model answer is `:ai`; any
  failure is `:fallback` with the reason, and its `value` is the keyword match
  (`nil` when the words match nothing). Bad text makes no call.
  """
  @spec interpret_goal(Scope.t(), String.t()) ::
          {:ok, Result.t()} | {:error, :blank | :too_long}
  def interpret_goal(%Scope{} = scope, text) do
    with {:ok, text} <- check_goal_text(text) do
      graph = Profiles.graph(scope)

      case ask(scope, Requests.interpret_goal(text, graph)) do
        {:ok, %Response{value: %GoalInterpretation{} = value, model: model}} ->
          {:ok, %Result{status: :ai, value: value, model: model}}

        {:error, %Error{} = error} ->
          reason = Error.shown_reason(error)
          {:ok, keyword_result(graph, text, reason)}
      end
    end
  end

  @doc """
  The keyword result for `text`, for a caller whose task crashed
  (`{:exit, _}`): the same `:fallback` result `interpret_goal/2` gives on failure.
  """
  @spec interpret_goal_fallback(Scope.t(), String.t(), Error.reason()) :: Result.t()
  def interpret_goal_fallback(%Scope{} = scope, text, reason) when is_binary(text) do
    keyword_result(Profiles.graph(scope), String.trim(text), reason)
  end

  @doc """
  Makes the interpreted goal the active one. An `:ai` result is stored with
  source `:ai` and origin `:ai`; a fallback with source and origin `:keywords`.
  A fallback that matched nothing is `{:error, :no_match}`.
  """
  @spec adopt_goal(Scope.t(), Result.t(), String.t()) ::
          {:ok, Goal.t()} | {:error, term()}
  def adopt_goal(%Scope{}, %Result{value: nil}, _text), do: {:error, :no_match}

  def adopt_goal(
        %Scope{} = scope,
        %Result{status: status, value: %GoalInterpretation{} = gi},
        text
      )
      when status in [:ai, :fallback] do
    origin = if status == :ai, do: :ai, else: :keywords

    attrs = %{
      kind: gi.kind,
      title: gi.title,
      description: String.trim(text),
      source: origin
    }

    Profiles.set_goal(scope, attrs, GoalInterpretation.to_targets(gi, origin))
  end

  @doc """
  Writes the notes for one step of the active path. It always asks. An answer
  is stored on the step (`coach`, unless the step is gone by then) and returned as `:ai`. A failure returns the
  step's stored notes as `:cached` with the reason, else the standard notes as
  `:fallback`; fallbacks are never stored. Another user's step is `:not_found`.
  """
  @spec transfer_notes(Scope.t(), Ecto.UUID.t()) :: {:ok, Result.t()} | {:error, :not_found}
  def transfer_notes(%Scope{} = scope, step_id) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      graph = Profiles.graph(scope)
      levels = Paths.known_levels(scope)
      profile = Profiles.get_profile(scope)

      context = %{
        goal_title: profile.active_goal.title,
        session_minutes: profile.session_minutes
      }

      names = Map.new(graph.skills, fn {key, skill} -> {key, skill.name} end)

      case ask(scope, Requests.transfer_notes(step, names, levels, context)) do
        {:ok, %Response{value: %TransferNotes{} = notes, model: model}} ->
          store = %{
            "notes" => TransferNotes.to_map(notes),
            "model" => model,
            "at" => DateTime.utc_now() |> DateTime.to_iso8601()
          }

          store_notes(scope, step.id, store)
          {:ok, %Result{status: :ai, value: notes, model: model}}

        {:error, %Error{} = error} ->
          reason = Error.shown_reason(error)
          {:ok, notes_without_answer(scope, step, graph, reason)}
      end
    end
  end

  @doc """
  The stored notes of a step as a `:cached` result (no reason), or `nil` when
  it has none. Pure.
  """
  @spec cached_notes(PathStep.t()) :: Result.t() | nil
  def cached_notes(%PathStep{coach: %{"notes" => %{} = notes} = coach}) do
    %Result{status: :cached, value: TransferNotes.load(notes), model: coach["model"]}
  end

  def cached_notes(%PathStep{}), do: nil

  @doc """
  What to show when the model gave nothing for a step (also when its task
  crashed): the stored notes as `:cached`, else the standard notes as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec transfer_notes_fallback(Scope.t(), Ecto.UUID.t(), Error.reason()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def transfer_notes_fallback(%Scope{} = scope, step_id, reason) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      {:ok, notes_without_answer(scope, step, Profiles.graph(scope), reason)}
    end
  end

  @doc """
  Explains in plain words what a version of the path changed. It always asks.
  An answer is stored on the version (`coach`) and returned as `:ai`. A failure
  returns the stored explanation as `:cached` with the reason, else `fallback`
  (the caller's sentences, built from the diff) as `:fallback`; fallbacks are
  never stored. `figures` are the study time and finish change as the app
  words them, for the prompt (see `UformWeb.PlanText.replan_figures/1`). A version with no diff, or another user's, is `:not_found`.
  """
  @spec explain_replan(Scope.t(), Ecto.UUID.t(), [String.t()], map()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def explain_replan(%Scope{} = scope, path_id, fallback, figures \\ %{})
      when is_list(fallback) do
    case Paths.get_version(scope, path_id) do
      {:ok, %LearningPath{diff: %{} = diff} = path} ->
        explain(scope, path, diff, fallback, figures)

      {:ok, %LearningPath{}} ->
        {:error, :not_found}

      {:error, :not_found} ->
        {:error, :not_found}
    end
  end

  defp explain(scope, path, diff, fallback, figures) do
    names = scope |> Profiles.graph() |> Map.fetch!(:skills) |> skill_names()
    context = %{goal_title: goal_title(scope), version: path.version, figures: figures}

    case ask(scope, Requests.explain_replan(diff, names, context)) do
      {:ok, %Response{value: %ReplanExplanation{sentences: sentences}, model: model}} ->
        store = %{
          "explanation" => sentences,
          "model" => model,
          "at" => DateTime.utc_now() |> DateTime.to_iso8601()
        }

        # a version that vanished mid-call can't hold it; the answer still shows
        _ = Paths.put_path_coach(scope, path.id, store)
        {:ok, %Result{status: :ai, value: sentences, model: model}}

      {:error, %Error{} = error} ->
        {:ok, explanation_without_answer(path, fallback, Error.shown_reason(error))}
    end
  end

  @doc """
  The stored explanation of a version as a `:cached` result (no reason), or
  `nil` when it has none. Pure.
  """
  @spec cached_explanation(LearningPath.t()) :: Result.t() | nil
  def cached_explanation(%LearningPath{coach: %{"explanation" => [_ | _] = sentences} = coach}),
    do: %Result{status: :cached, value: sentences, model: coach["model"]}

  def cached_explanation(%LearningPath{}), do: nil

  @doc """
  What to show when the model gave nothing for a version (also when its task
  crashed): the stored explanation as `:cached`, else `fallback` as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec explain_replan_fallback(LearningPath.t(), [String.t()], Error.reason()) :: Result.t()
  def explain_replan_fallback(%LearningPath{} = path, fallback, reason),
    do: explanation_without_answer(path, fallback, reason)

  defp explanation_without_answer(path, fallback, reason) do
    case cached_explanation(path) do
      %Result{} = cached -> %Result{cached | reason: reason}
      nil -> %Result{status: :fallback, value: fallback, reason: reason}
    end
  end

  defp skill_names(skills), do: Map.new(skills, fn {key, skill} -> {key, skill.name} end)

  defp goal_title(scope) do
    case Profiles.get_profile(scope) do
      %{active_goal: %{title: title}} -> title
      _ -> "your goal"
    end
  end

  # A step replanned away mid-call can't hold the notes; the paid answer is
  # still returned by the caller, just not stored.
  defp store_notes(scope, step_id, store) do
    case Paths.put_step_coach(scope, step_id, store) do
      {:ok, _step} -> :stored
      {:error, :not_found} -> :step_gone
    end
  end

  defp notes_without_answer(scope, step, graph, reason) do
    case cached_notes(step) do
      %Result{} = cached ->
        %Result{cached | reason: reason}

      nil ->
        session = Profiles.get_profile(scope).session_minutes
        value = Fallback.transfer_notes(step, graph, Paths.known_levels(scope), session)
        %Result{status: :fallback, value: value, reason: reason}
    end
  end

  defp keyword_result(graph, text, reason) do
    value =
      case Fallback.interpret_goal(text, graph, Catalog.dev().goal_templates) do
        {:ok, interpretation} -> interpretation
        :no_match -> nil
      end

    %Result{status: :fallback, value: value, reason: reason}
  end

  # The one place a coach call reaches the model: it stamps the user on the request.
  @spec ask(Scope.t(), Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
  defp ask(%Scope{user: user}, %Request{} = request) do
    LLM.ask(%Request{request | user_id: user.id})
  end
end
