defmodule Mix.Tasks.Uform.Llm.Record do
  @shortdoc "Records sanitized Claude answers as test fixtures"

  @moduledoc """
  Sends each sample request (`Uform.Coach.Samples.all/0`) to the real model and
  writes the sanitized answer to `priv/llm_fixtures/recorded/<kind>.json`.

      mix uform.llm.record [--check] [--only KIND]

  The key comes from the app's `:llm` config, which loads `.env` in dev; this
  task never reads, prints or accepts a key. It calls `Uform.LLM.Anthropic`
  directly, so chaos and the daily budget don't apply, and logs each call
  through `Uform.LLM.Usage.record/1`. Each answer must pass its request's
  `parse`. `--check` makes the calls and prints the results but writes
  nothing. `--only readiness_questions` sends that kind's sample alone, so
  the other recordings stay as they are. The hand-written
  `priv/llm_fixtures/<kind>.json` files, which the offline adapter serves,
  are left alone.

  Exits 1 when there is no key or any kind failed. A failed call is not retried.
  """

  use Mix.Task

  alias Uform.Coach.Samples
  alias Uform.LLM.{Anthropic, Error, Request, Response, Usage}

  @no_key "No API key: put ANTHROPIC_API_KEY in .env; the app loads it in dev."

  @impl Mix.Task
  def run(args) do
    {opts, _rest, invalid} =
      OptionParser.parse(args, strict: [check: :boolean, only: :string])

    if invalid != [], do: Mix.raise("Unknown or malformed option: #{inspect(invalid)}")
    samples = Samples.all()
    only = only_kind(opts[:only], samples)

    Mix.Task.run("app.start")

    case Application.get_env(:uform, :llm, [])[:api_key] do
      key when is_binary(key) and key != "" ->
        results =
          for request <- samples,
              only in [nil, request.kind],
              do: record(request, check?: opts[:check] == true)

        if Enum.any?(results, &(&1 != :ok)), do: exit({:shutdown, 1})

      _ ->
        Mix.shell().error(@no_key)
        exit({:shutdown, 1})
    end
  end

  # A kind is matched against the samples' own, never made into an atom.
  defp only_kind(nil, _samples), do: nil

  defp only_kind(name, samples) do
    kinds = Enum.map(samples, & &1.kind)

    Enum.find(kinds, &(Atom.to_string(&1) == name)) ||
      Mix.raise("Unknown kind #{inspect(name)}; one of: #{Enum.join(kinds, ", ")}")
  end

  defp record(%Request{kind: kind} = request, check?: check?) do
    started = System.monotonic_time(:millisecond)
    result = Anthropic.complete(request)
    latency = System.monotonic_time(:millisecond) - started

    outcome =
      case result do
        {:ok, %Response{} = response} -> validate_and_write(request, response, check?)
        {:error, %Error{} = error} -> {:error, error.reason, error.model, tokens(error)}
      end

    log_usage(kind, result, outcome, latency)
    print(kind, outcome)
    if match?({:ok, _, _}, outcome), do: :ok, else: :failed
  end

  defp validate_and_write(request, response, check?) do
    case request.parse.(response.json) do
      {:ok, _value} ->
        unless check?, do: write(request.kind, response.raw)
        {:ok, response.model, tokens(response)}

      {:error, reason} ->
        {:error, {:invalid_output, reason}, response.model, tokens(response)}
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  # The kind comes from Request.kinds/0, never from user input.
  defp write(kind, raw) do
    dir = Path.join(File.cwd!(), "priv/llm_fixtures/recorded")
    File.mkdir_p!(dir)
    json = raw |> Samples.sanitize() |> Jason.encode!(pretty: true)
    File.write!(Path.join(dir, "#{kind}.json"), json <> "\n")
  end

  defp tokens(%{input_tokens: i, output_tokens: o}), do: {i || 0, o || 0}

  defp log_usage(kind, result, outcome, latency) do
    {model, {input, output}} =
      case outcome do
        {:ok, model, tokens} -> {model, tokens}
        {:error, _reason, model, tokens} -> {model, tokens}
      end

    attrs = %{
      kind: kind,
      model: model,
      input_tokens: input,
      output_tokens: output,
      latency_ms: latency,
      outcome:
        if(match?({:ok, _}, result) and match?({:ok, _, _}, outcome), do: :ok, else: :error)
    }

    attrs =
      case {result, outcome} do
        {{:error, %Error{reason: reason}}, _} -> Map.put(attrs, :error_reason, reason)
        {_, {:error, _, _, _}} -> Map.put(attrs, :error_reason, :invalid_output)
        _ -> attrs
      end

    Usage.record(attrs)
  end

  defp print(kind, {:ok, model, {input, output}}),
    do: Mix.shell().info("#{kind}  #{model}  #{input} in / #{output} out  ok")

  defp print(kind, {:error, reason, model, {input, output}}),
    do: Mix.shell().error("#{kind}  #{model}  #{input} in / #{output} out  #{inspect(reason)}")
end
