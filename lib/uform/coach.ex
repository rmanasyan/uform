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
  alias Uform.Coach.{Fallback, GoalInterpretation, Requests, Result}
  alias Uform.LLM
  alias Uform.LLM.{Error, Request, Response}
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

        {:error, %Error{reason: reason}} ->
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
