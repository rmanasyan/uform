defmodule UformWeb.CoachCalls do
  @moduledoc """
  The plumbing a LiveView shares for coach calls kept per id: transfer notes
  per step (Today, Path) and replan explanations per version (Progress).

  The calls for one screen live in a map assign, `field`, from an id to the
  call's state: a `Uform.Coach.Result`, `:loading` (asking, with nothing to
  show yet) or `{:loading, previous}` (asking again, with the earlier result
  still shown). Each call runs as `start_async({field, id}, ...)` under
  `Uform.TaskSupervisor`, so the LiveView's `handle_async({field, id}, ...)`
  hands its result to `settle/5`.

  The caller decides when to ask: `asking?/3` lets it start nothing while a
  call for that id is running. Asking again over a shown result is held
  (`hold/2`), so Ask again stays busy for a moment even when the call fails
  at once.
  """

  import Phoenix.Component, only: [update: 3]
  import Phoenix.LiveView, only: [start_async: 4]

  alias Phoenix.LiveView.Socket
  alias Uform.Coach.Result

  @typedoc "The state of one call: its result, or a call in flight."
  @type state :: Result.t() | :loading | {:loading, Result.t()}

  @typedoc "What a coach call returns: a result, or `:not_found` for a gone id."
  @type outcome :: {:ok, Result.t()} | {:error, :not_found}

  @doc """
  Starts the call `fun` for `id`, keyed `{field, id}`. What `id` shows stays
  under the call (`asking/1`); asking again over it is held (`hold/2`).
  """
  @spec ask(Socket.t(), atom(), term(), (-> outcome())) :: Socket.t()
  def ask(%Socket{} = socket, field, id, fun) when is_atom(field) and is_function(fun, 0) do
    state = asking(socket.assigns |> Map.fetch!(field) |> Map.get(id))
    call = if match?({:loading, %Result{}}, state), do: hold(fun), else: fun

    socket
    |> update(field, &Map.put(&1, id, state))
    |> start_async({field, id}, call, supervisor: Uform.TaskSupervisor)
  end

  @doc """
  `fun`, held so that it takes at least `ms`: by default `:ask_again_hold_ms`
  (about half a second). A retry that fails at once (a fault, a refused
  request) would otherwise show Ask again busy for a few milliseconds and the
  same fallback again, as if the press did nothing. A call that raises (a
  coach bug, whose fallback the caller shows) is held too. Run it in the
  task, never in the LiveView.
  """
  @spec hold((-> result), non_neg_integer()) :: (-> result) when result: term()
  def hold(fun, ms \\ hold_ms()) when is_function(fun, 0) and is_integer(ms) and ms >= 0 do
    fn ->
      started = System.monotonic_time(:millisecond)

      try do
        fun.()
      after
        left = ms - (System.monotonic_time(:millisecond) - started)
        if left > 0, do: Process.sleep(left)
      end
    end
  end

  defp hold_ms, do: Application.get_env(:uform, :ask_again_hold_ms, 500)

  @doc "True while a call for `id` is running."
  @spec asking?(Socket.t(), atom(), term()) :: boolean()
  def asking?(%Socket{assigns: assigns}, field, id) when is_atom(field),
    do: assigns |> Map.fetch!(field) |> Map.get(id) |> loading?()

  @doc """
  Settles the call for `id` from its `handle_async` result: a `Result` is
  shown, and an id that is gone (`:not_found`, a step replanned away or a
  version removed) shows nothing. A crashed task (`{:exit, _}`, a coach bug)
  shows what `on_exit` gives, the call's fallback.
  """
  @spec settle(
          Socket.t(),
          atom(),
          term(),
          {:ok, outcome()} | {:exit, term()},
          (-> outcome())
        ) :: Socket.t()
  def settle(socket, field, id, async_result, on_exit)

  def settle(%Socket{} = socket, field, id, {:ok, outcome}, _on_exit),
    do: put_outcome(socket, field, id, outcome)

  def settle(%Socket{} = socket, field, id, {:exit, _reason}, on_exit)
      when is_function(on_exit, 0),
      do: put_outcome(socket, field, id, on_exit.())

  defp put_outcome(socket, field, id, {:ok, %Result{} = result}),
    do: update(socket, field, &Map.put(&1, id, result))

  defp put_outcome(socket, field, id, {:error, :not_found}),
    do: update(socket, field, &Map.delete(&1, id))

  @doc """
  Whether a state is a call in flight: `:loading` (nothing to show yet) or
  `{:loading, previous}` (asking again over the result shown).
  """
  @spec loading?(term()) :: boolean()
  def loading?(:loading), do: true
  def loading?({:loading, _previous}), do: true
  def loading?(_other), do: false

  @doc """
  The state of asking again: the result already shown stays under the call
  (`{:loading, previous}`), or `:loading` when there is none.
  """
  @spec asking(term()) :: :loading | {:loading, Result.t()}
  def asking(%Result{} = previous), do: {:loading, previous}
  def asking({:loading, %Result{}} = asking), do: asking
  def asking(_nothing), do: :loading
end
