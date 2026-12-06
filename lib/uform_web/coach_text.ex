defmodule UformWeb.CoachText do
  @moduledoc """
  The words for coach output: why the AI gave nothing usable, as a short
  phrase for an `ai_badge` reason (sentence case, no punctuation), and the
  sentence for a transfer-notes adjustment.
  """

  alias Uform.LLM.Error
  alias UformWeb.Format

  @doc "A short phrase for why a model call produced nothing usable."
  @spec reason(Error.reason()) :: String.t()
  def reason(:timeout), do: "AI took too long"
  def reason(:rate_limited), do: "AI is rate limited"
  def reason(:overloaded), do: "AI is overloaded"
  def reason(:unavailable), do: "AI is unavailable"
  def reason(:unauthorized), do: "AI key rejected"
  def reason(:bad_request), do: "AI is unavailable"
  def reason(:invalid_output), do: "AI answer failed checks"
  def reason(:off_catalog), do: "AI named a skill outside the catalog"
  def reason(:refused), do: "AI declined"
  def reason(:max_tokens), do: "AI answer was cut off"
  def reason(:circuit_open), do: "AI paused after errors"
  def reason(:budget_exceeded), do: "Daily AI budget used"
  def reason(:throttled), do: "Too many AI requests. Try again in a few minutes"
  def reason(:disabled), do: "AI is off"

  @doc """
  The sentence for a transfer-notes adjustment, or `nil` when there's nothing
  to say. It is advice: nothing changes the estimate. `keep` (and a shorten
  of nothing) gives `nil`. `shorten` says how much less, in hours when the
  step's estimate (`minutes`) is known; `skip` points at the screen's skip
  control by its label. The model's reason follows as its own sentence.
  """
  @spec adjust(
          %{action: atom(), pct: integer() | nil, reason: String.t() | nil} | nil,
          integer() | nil,
          String.t()
        ) :: String.t() | nil
  def adjust(adjust, minutes \\ nil, skip_label \\ "Skip, I know it")

  def adjust(%{action: :shorten, pct: pct, reason: reason}, minutes, _skip_label)
      when is_integer(pct) and pct > 0 do
    less =
      case minutes do
        minutes when is_integer(minutes) and minutes > 0 ->
          "#{Format.duration(max(round(minutes * pct / 100), 1))} less (#{pct}%)"

        _unknown ->
          "#{pct}% less"
      end

    join(["This step could take about #{less}.", sentence(reason)])
  end

  def adjust(%{action: :skip, reason: reason}, _minutes, skip_label) do
    join([
      "You may know this already.",
      sentence(reason),
      "If so, skip it with \"#{skip_label}\"."
    ])
  end

  def adjust(_none_or_keep, _minutes, _skip_label), do: nil

  @unit ~r/(\d) (h|min|minutes?|hours?|hrs?|days?|weeks?)\b/u

  @doc """
  `text` with a no-break space (U+00A0) between a number and its unit (`7.2 h`,
  `40 min`, `20 minutes`, `2 hours`, `11 days`, `2 weeks`), so a phone's line never breaks between
  them. The model copies the app's figures with plain spaces; `UformWeb.Format`
  keeps its own plain space.
  """
  @spec glue_units(String.t()) :: String.t()
  def glue_units(text) when is_binary(text), do: Regex.replace(@unit, text, "\\1\u00A0\\2")

  defp join(parts), do: parts |> Enum.reject(&(&1 == "")) |> Enum.join(" ")

  @doc """
  `text` as a sentence of its own: trimmed, its first letter capitalised (unless
  it starts with a command or code span), and a
  full stop added unless it already ends in one (or in `…`, where a cut
  left it). Blank gives `""`.
  """
  @spec sentence(term()) :: String.t()
  def sentence(text) when is_binary(text) do
    case String.trim(text) do
      "" ->
        ""

      text ->
        text = if code_like?(text), do: text, else: capitalise(text)
        if String.ends_with?(text, [".", "!", "?", "…"]), do: text, else: text <> "."
    end
  end

  def sentence(_), do: ""

  @commands ~w(kubectl docker mix git npm npx cargo curl psql iex elixir go python pip)

  defp capitalise(text) do
    {first, rest} = String.split_at(text, 1)
    String.upcase(first) <> rest
  end

  # A sentence that starts with a command or a code span keeps its first letter:
  # a backtick span, a known command, or a first word with a path, option or
  # call in it.
  defp code_like?(text) do
    [first | _] = String.split(text, ~r/\s+/, parts: 2)

    String.starts_with?(text, "`") or first in @commands or
      (String.contains?(first, [">", "/", ".", "-", "_"]) and first == String.downcase(first))
  end
end
