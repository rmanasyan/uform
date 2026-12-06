defmodule Uform.LLM.Anthropic do
  @moduledoc """
  The Anthropic Messages API over Req.

  Sends one JSON-schema structured-output request and maps every failure to a
  `Uform.LLM.Error` by HTTP status and `error.type`, never by message text.
  It waits `receive_timeout_ms` for the answer, or 2 s less than a request's
  own `timeout_ms`.
  Req's built-in retry doesn't cover 529, so `retry/2` is our own.
  """

  @behaviour Uform.LLM

  require Logger

  alias Uform.LLM.{Error, Request, Response}

  @version "2026-10-21"
  @beta "server-side-fallback-2026-07-01"
  @retry_statuses [429, 500, 502, 503, 504, 529]

  @impl true
  @spec complete(Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
  def complete(%Request{} = request), do: complete(request, [])

  @doc """
  Like `complete/1`, with `opts` overriding the `:llm` config keys (`api_key`,
  `model`, `base_url`, `server_fallback`, `workspace_id`, `req_options`).
  """
  @spec complete(Request.t(), keyword()) :: {:ok, Response.t()} | {:error, Error.t()}
  def complete(%Request{} = request, opts) do
    config = Keyword.merge(Application.get_env(:uform, :llm, []), opts)

    case config[:api_key] do
      key when is_binary(key) and key != "" -> post(request, key, config)
      _ -> {:error, Error.new(:disabled)}
    end
  end

  defp post(request, key, config) do
    fallback? = Keyword.get(config, :server_fallback, true)

    req =
      [
        base_url: config[:base_url],
        json: body(request, config[:model], fallback?),
        headers: headers(key, fallback?, config[:workspace_id]),
        receive_timeout: receive_timeout(request, config),
        # retry/3 reads the raw body to spot a spend cap, so it must not be gzipped
        compressed: false,
        retry: &retry(&1, &2, config),
        max_retries: 2
      ]
      |> Req.new()
      |> Req.merge(Keyword.get(config, :req_options, []))

    case Req.post(req, url: "/v1/messages") do
      {:ok, %Req.Response{status: 200, body: %{} = body}} ->
        Response.from_api(body)

      {:ok, %Req.Response{status: 200}} ->
        {:error, Error.new(:invalid_output)}

      {:ok, %Req.Response{} = resp} ->
        log_failure(resp)
        {:error, http_error(resp)}

      {:error, exception} ->
        {:error, transport_error(exception)}
    end
  end

  # A request with its own deadline (`timeout_ms`) waits 2 s under it (half of
  # a deadline under 4 s), so the adapter gives up as `:timeout` before the
  # facade kills its task.
  defp receive_timeout(%Request{timeout_ms: ms}, _config) when is_integer(ms),
    do: max(ms - 2_000, div(ms, 2))

  defp receive_timeout(_request, config), do: config[:receive_timeout_ms]

  defp body(request, model, fallback?) do
    base = %{
      model: model,
      max_tokens: request.max_tokens,
      system: request.system,
      messages: [%{role: "user", content: request.prompt}],
      output_config: %{
        effort: Atom.to_string(request.effort),
        format: %{type: "json_schema", schema: request.schema}
      }
    }

    if fallback?, do: Map.put(base, :fallbacks, "default"), else: base
  end

  defp headers(key, fallback?, workspace_id) do
    base = [{"x-api-key", key}, {"anthropic-version", @version}]
    base = if fallback?, do: base ++ [{"anthropic-beta", @beta}], else: base

    # A key that isn't scoped to a workspace needs the workspace named.
    if is_binary(workspace_id) and workspace_id != "",
      do: base ++ [{"anthropic-workspace-id", workspace_id}],
      else: base
  end

  # One warning per failed call: the status and the API's own error, never
  # the request headers or the key.
  defp log_failure(%Req.Response{status: status, body: body}) do
    message =
      case body do
        %{"error" => %{"message" => message}} when is_binary(message) ->
          String.slice(message, 0, 300)

        _ ->
          nil
      end

    Logger.warning(
      "Anthropic API error: status=#{status} type=#{inspect(error_type(body))} message=#{inspect(message)}"
    )
  end

  # A spend cap is never retried, nor is a `retry-after` beyond the cap: waiting
  # less than the API asked would only fail again, so the fallback shows now.
  defp retry(_req, %Req.Response{status: status} = resp, config) when status in @retry_statuses do
    with false <- spend_cap?(resp),
         {:ok, ms} <- delay(resp, config) do
      {:delay, ms}
    else
      _ -> false
    end
  end

  defp retry(_req, %Req.Response{}, _config), do: false

  defp retry(_req, %Req.TransportError{reason: reason}, config)
       when reason in [:econnrefused, :closed],
       do: {:delay, config[:retry_delay_ms] || 1_000}

  defp retry(_req, _exception, _config), do: false

  defp delay(resp, config) do
    default = config[:retry_delay_ms] || 1_000
    cap = config[:max_retry_delay_ms] || 4_000

    with [value | _] <- Req.Response.get_header(resp, "retry-after"),
         {seconds, _} <- Integer.parse(value) do
      ms = max(seconds, 0) * 1000
      if ms <= cap, do: {:ok, ms}, else: :too_long
    else
      _ -> {:ok, default}
    end
  end

  defp spend_cap?(%Req.Response{body: body}),
    do: error_code(body) == "enforced_spend_limit_reached"

  defp error_code(%{"error" => %{"details" => %{"error_code" => code}}}), do: code

  # The retry step can see the body before Req has decoded it.
  defp error_code(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = decoded} -> error_code(decoded)
      _ -> nil
    end
  end

  defp error_code(_), do: nil

  defp error_type(%{"error" => %{"type" => type}}), do: type
  defp error_type(_), do: nil

  defp http_error(%Req.Response{status: status, body: body}) do
    type = error_type(body)

    reason =
      cond do
        status == 429 and error_code(body) == "enforced_spend_limit_reached" -> :budget_exceeded
        status == 429 -> :rate_limited
        status in [401, 403] -> :unauthorized
        status in 400..499 -> :bad_request
        status == 529 -> :overloaded
        status == 504 -> :timeout
        true -> :unavailable
      end

    Error.new(reason, detail: {status, type})
  end

  defp transport_error(%Req.TransportError{reason: :timeout}), do: Error.new(:timeout)
  defp transport_error(exception), do: Error.new(:unavailable, detail: exception)
end
