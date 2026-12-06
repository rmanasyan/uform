defmodule Uform.LLM.Response do
  @moduledoc """
  A decoded model answer. `json` is the model's JSON object; `value` stays nil
  until the facade runs the request's `parse` function on it.
  """

  alias Uform.LLM.Error

  defstruct [:json, :value, :model, :stop_reason, :raw, input_tokens: 0, output_tokens: 0]

  @type t :: %__MODULE__{
          json: map() | nil,
          value: term(),
          model: String.t() | nil,
          stop_reason: String.t() | nil,
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          raw: map() | nil
        }

  @doc """
  Reads a Messages API body. The `stop_reason` is checked before any content is
  read, and the answer is the first `text` block (earlier blocks may be thinking
  or fallback markers).
  """
  @spec from_api(map()) :: {:ok, t()} | {:error, Error.t()}
  def from_api(%{} = body) do
    usage = Map.get(body, "usage") || %{}
    model = body["model"]
    stop = body["stop_reason"]

    meta = [
      model: model,
      input_tokens: usage["input_tokens"] || 0,
      output_tokens: usage["output_tokens"] || 0
    ]

    case stop do
      "refusal" ->
        {:error,
         Error.new(:refused, [detail: get_in(body, ["stop_details", "category"])] ++ meta)}

      "max_tokens" ->
        {:error, Error.new(:max_tokens, meta)}

      "end_turn" ->
        decode(body, meta)

      _other ->
        {:error, Error.new(:invalid_output, [detail: {:stop_reason, stop}] ++ meta)}
    end
  end

  defp decode(body, meta) do
    with %{"text" => text} when is_binary(text) <-
           body
           |> Map.get("content", [])
           |> List.wrap()
           |> Enum.find(&(is_map(&1) and &1["type"] == "text")),
         {:ok, %{} = json} <- Jason.decode(text) do
      {:ok,
       struct!(
         __MODULE__,
         [json: json, stop_reason: body["stop_reason"], raw: body] ++ meta
       )}
    else
      _ -> {:error, Error.new(:invalid_output, meta)}
    end
  end
end
