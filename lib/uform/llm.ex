defmodule Uform.LLM do
  @moduledoc """
  The one door to a language model.

  The behaviour is what every adapter implements (`Uform.LLM.Anthropic`,
  `Uform.LLM.Fake`, and `Uform.LLM.Chaos`, which wraps the configured one to
  fail on purpose). `ask/1` is the facade the app calls. In order it:

    1. refuses when this learner is over their per-window limit (`:throttled`);
    2. refuses when today's token budget is spent (`:budget_exceeded`);
    3. refuses while the circuit is open (`:circuit_open`);
    4. runs the adapter in a supervised task under a deadline, the request's
       `timeout_ms` or else the configured one (`:timeout`, or
       `:unavailable` if the task crashes);
    5. validates the answer with the request's `parse` (`:invalid_output`);
    6. melts the circuit on transport-level failures;
    7. writes one `llm_calls` row per ask, fast-fails included.

  The adapter call, the parse and the row of a call that finishes are done by
  the inner task. The caller writes the row for a fast-fail, a timeout or a
  crash, since the task never got to. In the rare case that the task writes
  its row just as the deadline passes, a timed-out ask leaves two rows. The
  whole ask runs in a `[:uform, :llm, :call]` telemetry span.
  """

  require Logger

  alias Uform.LLM.{Chaos, Circuit, Error, Request, Response, Usage}
  alias Uform.RateLimit

  @circuit :uform_llm

  @doc "Runs one request and returns the decoded answer, or an error with a reason."
  @callback complete(Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}

  @doc """
  Asks the model. Never raises for a model failure: it returns
  `{:error, %Uform.LLM.Error{}}` with the reason. A database outage is not a
  model failure: the budget check reads `llm_calls` and raises.
  """
  @spec ask(Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
  def ask(%Request{} = request) do
    :telemetry.span([:uform, :llm, :call], %{kind: request.kind}, fn ->
      result = run(request)
      {result, measurements(result), metadata(request, result)}
    end)
  end

  @doc "True when the chaos adapter should replace the real one (see `Uform.LLM.Chaos`)."
  @spec chaos_enabled?() :: boolean()
  def chaos_enabled?, do: config(:chaos_enabled) == true

  @doc "The adapter a call goes to: `Uform.LLM.Chaos` when chaos is on, else the configured one."
  @spec adapter() :: module()
  def adapter, do: if(chaos_enabled?(), do: Uform.LLM.Chaos, else: config(:adapter))

  defp run(request) do
    with :ok <- check_throttle(request),
         :ok <- check_budget(),
         :ok <- check_circuit() do
      call(request)
    else
      {:error, reason} -> fast_fail(request, reason)
    end
  end

  # One learner can't spend everyone's tokens; a throttled call fails fast and
  # never counts against the shared circuit.
  defp check_throttle(%Request{user_id: user_id}) when not is_nil(user_id) do
    case RateLimit.check(:llm, to_string(user_id)) do
      :ok -> :ok
      :deny -> {:error, :throttled}
    end
  end

  defp check_throttle(_request), do: :ok

  defp check_budget do
    with budget when is_integer(budget) <- config(:daily_token_budget),
         true <- Usage.tokens_on(Date.utc_today()) >= budget do
      {:error, :budget_exceeded}
    else
      _ -> :ok
    end
  end

  defp check_circuit do
    if circuit?() and Circuit.ask(@circuit) == :blown,
      do: {:error, :circuit_open},
      else: :ok
  end

  defp circuit?, do: config(:circuit) == true

  defp fast_fail(request, reason) do
    error = Error.new(reason, model: config(:model))
    record(request, {:error, error}, 0)
    {:error, error}
  end

  defp call(request) do
    started = now_ms()
    adapter = adapter()

    task =
      Task.Supervisor.async_nolink(Uform.TaskSupervisor, fn ->
        result = complete_and_parse(adapter, request)
        record(request, result, now_ms() - started)
        result
      end)

    deadline = request.timeout_ms || config(:timeout_ms)

    result =
      case Task.yield(task, deadline) || Task.shutdown(task, :brutal_kill) do
        {:ok, result} ->
          result

        nil ->
          failed(request, :timeout, started, chaos_detail(adapter, request))

        {:exit, _reason} ->
          failed(request, :unavailable, started, nil)
      end

    maybe_melt(result)
    result
  end

  # Transport failures count against the circuit, only while it is on.
  defp maybe_melt({:error, %Error{} = error}) do
    if circuit?() and Error.melts?(error), do: Circuit.melt(@circuit)
    :ok
  end

  defp maybe_melt(_result), do: :ok

  # The inner task never got to write its row.
  defp failed(request, reason, started, detail) do
    error = Error.new(reason, model: model_for(detail, nil), detail: detail)
    record(request, {:error, error}, now_ms() - started)
    {:error, error}
  end

  # An injected outcome is always the chaos model's, whatever the error holds.
  defp model_for({:chaos, _}, _model), do: "chaos"
  defp model_for(_detail, model), do: model || config(:model)

  # A deadline hit while the chaos adapter is holding the call is injected, so
  # it must not melt the circuit either.
  defp chaos_detail(Chaos, %Request{user_id: id}) do
    if Chaos.fault(id) == :timeout, do: {:chaos, :timeout}
  end

  defp chaos_detail(_adapter, _request), do: nil

  defp complete_and_parse(adapter, request) do
    case adapter.complete(request) do
      {:ok, %Response{} = response} -> parse(request, response)
      {:error, %Error{}} = error -> error
    end
  end

  defp parse(request, response) do
    case safe_parse(request.parse, response.json) do
      {:ok, value} ->
        {:ok, %{response | value: value}}

      {:error, detail} ->
        {:error,
         Error.new(:invalid_output,
           detail: if(off_catalog?(detail), do: :off_catalog, else: detail),
           model: response.model,
           input_tokens: response.input_tokens,
           output_tokens: response.output_tokens
         )}
    end
  end

  # True when the parse failed only because a skill key isn't in the catalog
  # (an `:inclusion` check on a `key` or `from` field, however deeply nested).
  defp off_catalog?(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {_message, opts} -> opts[:validation] end)
    |> off_catalog_fields?()
  end

  defp off_catalog?(_other), do: false

  defp off_catalog_fields?(errors) when is_map(errors) do
    Enum.any?(errors, fn
      {field, [:inclusion | _]} when field in [:key, :from] -> true
      {_field, nested} -> off_catalog_fields?(nested)
    end)
  end

  defp off_catalog_fields?(list) when is_list(list), do: Enum.any?(list, &off_catalog_fields?/1)
  defp off_catalog_fields?(_other), do: false

  defp safe_parse(fun, json) do
    case fun.(json) do
      {:ok, _} = ok -> ok
      {:error, _} = error -> error
      other -> {:error, {:bad_parse_return, other}}
    end
  rescue
    exception -> {:error, exception}
  end

  defp record(request, result, latency_ms) do
    attrs =
      case result do
        {:ok, %Response{} = r} ->
          %{
            model: r.model,
            input_tokens: r.input_tokens,
            output_tokens: r.output_tokens,
            outcome: :ok
          }

        {:error, %Error{} = e} ->
          %{
            model: model_for(e.detail, e.model),
            input_tokens: e.input_tokens,
            output_tokens: e.output_tokens,
            outcome: :error,
            error_reason: e.reason
          }
      end

    attrs =
      Map.merge(attrs, %{kind: request.kind, user_id: request.user_id, latency_ms: latency_ms})

    case Usage.record(attrs) do
      {:ok, _} ->
        :ok

      {:error, changeset} ->
        Logger.warning("llm_calls row not written: #{inspect(changeset.errors)}")
    end
  end

  defp measurements({:ok, %Response{} = r}),
    do: %{input_tokens: r.input_tokens, output_tokens: r.output_tokens}

  defp measurements({:error, %Error{} = e}),
    do: %{input_tokens: e.input_tokens, output_tokens: e.output_tokens}

  defp metadata(request, {:ok, %Response{} = r}),
    do: %{kind: request.kind, outcome: :ok, reason: nil, model: r.model}

  # The same model as the call's row, so the metrics drop exactly the chaos rows.
  defp metadata(request, {:error, %Error{} = e}),
    do: %{
      kind: request.kind,
      outcome: :error,
      reason: e.reason,
      model: model_for(e.detail, e.model)
    }

  defp now_ms, do: System.monotonic_time(:millisecond)

  defp config(key), do: :uform |> Application.get_env(:llm, []) |> Keyword.get(key)
end
