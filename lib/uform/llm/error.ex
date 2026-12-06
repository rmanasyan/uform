defmodule Uform.LLM.Error do
  @moduledoc """
  Why a model call produced no usable answer.

  `reason` is one of `reasons/0`; `detail`, `model` and the token counts carry
  whatever the API told us before the call failed.
  """

  @reasons [
    :timeout,
    :rate_limited,
    :overloaded,
    :unauthorized,
    :invalid_output,
    :off_catalog,
    :refused,
    :max_tokens,
    :circuit_open,
    :budget_exceeded,
    :throttled,
    :disabled,
    :unavailable,
    :bad_request
  ]

  @melting [:timeout, :rate_limited, :overloaded, :unavailable]

  defexception [:reason, detail: nil, model: nil, input_tokens: 0, output_tokens: 0]

  @type reason ::
          :timeout
          | :rate_limited
          | :overloaded
          | :unauthorized
          | :invalid_output
          | :off_catalog
          | :refused
          | :max_tokens
          | :circuit_open
          | :budget_exceeded
          | :throttled
          | :disabled
          | :unavailable
          | :bad_request

  @type t :: %__MODULE__{
          reason: reason(),
          detail: term(),
          model: String.t() | nil,
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer()
        }

  @doc "Every reason an error can carry."
  @spec reasons() :: [reason()]
  def reasons, do: @reasons

  @doc "Builds an error for `reason`, with optional `detail`, `model` and token counts."
  @spec new(reason(), keyword()) :: t()
  def new(reason, fields \\ []) when reason in @reasons do
    struct!(__MODULE__, [reason: reason] ++ fields)
  end

  @doc """
  True when this failure should count against the circuit breaker. Faults
  injected by `Uform.LLM.Chaos` (detail `{:chaos, _}`) never do.
  """
  @spec melts?(t()) :: boolean()
  def melts?(%__MODULE__{detail: {:chaos, _}}), do: false
  def melts?(%__MODULE__{reason: reason}), do: reason in @melting

  @doc """
  The reason to show for an error. An `:invalid_output` whose detail is
  `:off_catalog` (the answer named a skill the catalog lacks) shows as
  `:off_catalog`.
  """
  @spec shown_reason(t()) :: reason()
  def shown_reason(%__MODULE__{reason: :invalid_output, detail: :off_catalog}), do: :off_catalog
  def shown_reason(%__MODULE__{reason: reason}), do: reason

  @impl true
  def message(%__MODULE__{reason: reason, detail: nil}), do: "LLM call failed: #{reason}"

  def message(%__MODULE__{reason: reason, detail: detail}),
    do: "LLM call failed: #{reason} (#{inspect(detail)})"
end
