defmodule UformWeb.CoachText do
  @moduledoc """
  The words for coach output: why the AI gave nothing usable, as a short
  phrase for an `ai_badge` reason. Sentence case, no punctuation.
  """

  alias Uform.LLM.Error

  @doc "A short phrase for why a model call produced nothing usable."
  @spec reason(Error.reason()) :: String.t()
  def reason(:timeout), do: "AI took too long"
  def reason(:rate_limited), do: "AI is rate limited"
  def reason(:overloaded), do: "AI is overloaded"
  def reason(:unavailable), do: "AI is unavailable"
  def reason(:unauthorized), do: "AI key rejected"
  def reason(:bad_request), do: "AI request rejected"
  def reason(:invalid_output), do: "AI answer failed checks"
  def reason(:refused), do: "AI declined"
  def reason(:max_tokens), do: "AI answer was cut off"
  def reason(:circuit_open), do: "AI paused after errors"
  def reason(:budget_exceeded), do: "Daily AI budget used"
  def reason(:disabled), do: "AI is off"
end
