defmodule Uform.Coach.AlreadySaid do
  @moduledoc """
  The carry-over points already given on a path, so the coach doesn't repeat
  them in a later step. Pure.
  """

  alias Uform.Coach.Text
  alias Uform.Paths.PathStep

  @line_max 160
  @max_lines 12

  @doc """
  The step's own transfer note, then every carry-over note in the stored notes
  and topic list of the steps positioned before it (nearest first). Blanks and
  exact repeats are dropped, each line is clamped to 160 characters and at most
  12 are kept. Skipped steps have no position and are left out.
  """
  @spec lines([PathStep.t()], PathStep.t()) :: [String.t()]
  def lines(steps, %PathStep{} = step) when is_list(steps) do
    earlier =
      if is_integer(step.position) do
        steps
        |> Enum.filter(&(is_integer(&1.position) and &1.position < step.position))
        |> Enum.sort_by(& &1.position, :desc)
        |> Enum.flat_map(&step_notes/1)
      else
        []
      end

    [step.transfer_note | earlier]
    |> Enum.map(&clean/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.take(@max_lines)
  end

  defp step_notes(%PathStep{coach: %{} = coach}) do
    notes = for %{"note" => note} <- list(get_in(coach, ["notes", "carries_over"])), do: note

    syllabus =
      for %{"carry" => %{"note" => note}} <- list(get_in(coach, ["syllabus", "topics"])),
          do: note

    notes ++ syllabus
  end

  defp step_notes(%PathStep{}), do: []

  defp list(value) when is_list(value), do: Enum.filter(value, &is_map/1)
  defp list(_), do: []

  defp clean(text) when is_binary(text), do: text |> String.trim() |> Text.clamp(@line_max)
  defp clean(_), do: ""
end
