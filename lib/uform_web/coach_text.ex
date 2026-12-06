defmodule UformWeb.CoachText do
  @moduledoc """
  The words for coach output: why the AI gave nothing usable, as a short
  phrase for an `ai_badge` reason (sentence case, no punctuation), and the
  sentence for a transfer-notes adjustment.
  """

  alias Uform.LLM.Error

  @doc "A short phrase for why a model call produced nothing usable."
  @spec reason(Error.reason()) :: String.t()
  def reason(:timeout), do: "AI took too long"
  def reason(:rate_limited), do: "AI is rate limited"
  def reason(:overloaded), do: "AI is overloaded"
  def reason(:unavailable), do: "AI is unavailable"
  def reason(:unauthorized), do: "AI key rejected"
  def reason(:bad_request), do: "AI unavailable"
  def reason(:invalid_output), do: "AI answer failed checks"
  def reason(:refused), do: "AI declined"
  def reason(:max_tokens), do: "AI answer was cut off"
  def reason(:circuit_open), do: "AI paused after errors"
  def reason(:budget_exceeded), do: "Daily AI budget used"
  def reason(:disabled), do: "AI is off"

  @doc """
  The sentence for a transfer-notes adjustment, or `nil` when there's nothing
  to say. It is advice: nothing changes the estimate. `keep` (and a shorten
  of nothing) gives `nil`; `shorten` says how much less; `skip` points at
  skipping.
  """
  @spec adjust(%{action: atom(), pct: integer() | nil, reason: String.t() | nil} | nil) ::
          String.t() | nil
  def adjust(%{action: :shorten, pct: pct, reason: reason}) when is_integer(pct) and pct > 0 do
    head = "This could take about #{pct}% less"

    case clean(reason) do
      "" -> head <> "."
      reason -> "#{head}: #{reason}"
    end
  end

  def adjust(%{action: :skip, reason: reason}) do
    case clean(reason) do
      "" -> "You may know this already. If so, skip it."
      reason -> "You may know this already: #{String.trim_trailing(reason, ".")}. If so, skip it."
    end
  end

  def adjust(_none_or_keep), do: nil

  defp clean(text) when is_binary(text), do: String.trim(text)
  defp clean(_), do: ""
end
