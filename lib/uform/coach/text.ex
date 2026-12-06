defmodule Uform.Coach.Text do
  @moduledoc """
  Clamps the model's strings to a length without cutting a word in half.
  Pure.
  """

  @doc """
  `string` unchanged when it fits in `max` characters. Otherwise it is cut at
  the last sentence end within `max - 1` characters (when that keeps at least
  a third of `max`), else at the last word boundary, else hard, and `…` is
  appended, so the result is never longer than `max`.
  """
  @spec clamp(String.t(), pos_integer()) :: String.t()
  def clamp(string, max) when is_binary(string) and is_integer(max) and max > 1 do
    if String.length(string) <= max do
      string
    else
      room = String.slice(string, 0, max - 1)
      next = String.at(string, max - 1)
      cut = sentence_cut(room, next, max) || word_cut(room, next) || room
      String.trim_trailing(cut) <> "…"
    end
  end

  # up to and including the last . ! or ? that ends a sentence
  defp sentence_cut(room, next, max) do
    min = div(max, 3)

    ends =
      Regex.scan(~r/[.!?](?=\s)/, room, return: :index)
      |> Enum.map(fn [{at, _}] -> at + 1 end)
      |> then(fn ends ->
        if next in [nil, " ", "\n"] and ends_with_stop?(room),
          do: [String.length(room) | ends],
          else: ends
      end)

    case Enum.filter(ends, &(&1 >= min)) do
      [] -> nil
      found -> String.slice(room, 0, Enum.max(found))
    end
  end

  defp ends_with_stop?(room), do: String.ends_with?(room, [".", "!", "?"])

  # drops the unfinished last word
  defp word_cut(room, next) do
    if next in [" ", "\n"] or String.ends_with?(room, [" ", "\n"]) do
      room
    else
      case Regex.run(~r/^(.*\S)\s+\S*$/su, room) do
        [_, head] -> head
        nil -> nil
      end
    end
  end
end
