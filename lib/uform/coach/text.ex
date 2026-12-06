defmodule Uform.Coach.Text do
  @moduledoc """
  Clamps the model's strings to a length without cutting a word in half.
  Pure.
  """

  @doc """
  `string` unchanged when it fits in `max` characters. Otherwise it is cut at
  the last sentence end within `max - 1` characters (when that keeps at least
  a third of `max`), else at the last word boundary, else hard. A sentence cut
  ends as the sentence does; any other cut gets `…`. A cut never leaves a
  backtick unpaired: it backs up to before the opening one. The result is never
  longer than `max`; a `max` of 1 or less is a plain slice.

  Lengths and positions are graphemes throughout, so accents and typographic
  characters count once.
  """
  @spec clamp(String.t(), non_neg_integer()) :: String.t()
  def clamp(string, max) when is_binary(string) and is_integer(max) and max <= 1 do
    String.slice(string, 0, max(max, 0))
  end

  def clamp(string, max) when is_binary(string) and is_integer(max) do
    graphemes = String.graphemes(string)

    if length(graphemes) <= max do
      string
    else
      room = Enum.take(graphemes, max - 1)
      next = Enum.at(graphemes, max - 1)

      {kind, cut} =
        case sentence_cut(graphemes, max) do
          nil -> {:more, word_cut(room, next) || room}
          cut -> {:sentence, cut}
        end

      finish(kind, cut)
    end
  end

  # A cut that ends its sentence stays as it is; any other gets the ellipsis.
  # Either backs up out of an open backtick span, which counts as a cut.
  defp finish(kind, cut) do
    text = cut |> Enum.join() |> String.trim_trailing()

    case close_ticks(text) do
      ^text when kind == :sentence -> text
      fixed -> String.trim_trailing(fixed) <> "…"
    end
  end

  defp close_ticks(text) do
    if rem(length(String.split(text, "`")) - 1, 2) == 0 do
      text
    else
      text |> String.split("`") |> Enum.drop(-1) |> Enum.join("`")
    end
  end

  # The graphemes up to and including the last . ! or ? that ends a sentence
  # (followed by whitespace) within `max - 1` of them, if it keeps a third of `max`.
  defp sentence_cut(graphemes, max) do
    min = div(max, 3)

    ends =
      graphemes
      |> Enum.with_index(1)
      |> Enum.take(max - 1)
      |> Enum.filter(fn {g, count} ->
        g in [".", "!", "?"] and count >= min and blank?(Enum.at(graphemes, count))
      end)

    case List.last(ends) do
      nil -> nil
      {_g, count} -> Enum.take(graphemes, count)
    end
  end

  # drops the unfinished last word
  defp word_cut(room, next) do
    if blank?(next) or blank?(List.last(room)) do
      room
    else
      case room |> Enum.reverse() |> Enum.drop_while(&(not blank?(&1))) do
        [] -> nil
        rest -> Enum.reverse(rest)
      end
    end
  end

  defp blank?(nil), do: false
  defp blank?(g), do: String.trim(g) == ""
end
