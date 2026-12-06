defmodule Uform.Planning.Estimator do
  @moduledoc """
  Transparent time estimates: level-band hours x complexity, reduced by the best
  transfer from a known skill (capped), scaled by years of experience.
  """

  alias Uform.Planning.{Estimate, Requirement}
  alias Uform.Skills.Graph

  # Hours for the bands 0->1, 1->2, 2->3, 3->4.
  @band_hours [2, 8, 20, 40]
  @discount_cap 0.6
  @skip_below_minutes 30

  @doc """
  The threshold for skipping: a step whose estimate is under this many
  minutes is skipped (`Uform.Planning.Estimate` `skip?`).

      iex> Uform.Planning.Estimator.skip_below_minutes()
      30
  """
  @spec skip_below_minutes() :: pos_integer()
  def skip_below_minutes, do: @skip_below_minutes

  @doc """
  Estimates the minutes needed to move from `requirement.current` to
  `requirement.target`, given the learner's `levels` and `experience_years`.

  A skill missing from the graph uses complexity 1.0. The experience factor is
  1.2 below 1 year, 1.0 from 1 up to (not including) 3, 0.9 from 3 up to and
  including 7, and 0.85 above 7. `nil` years means experience doesn't apply
  (a field outside software): the factor is 1.0.
  """
  @spec estimate(Requirement.t(), Graph.t(), %{String.t() => 0..4}, number() | nil) ::
          Estimate.t()
  def estimate(%Requirement{} = req, %Graph{} = graph, levels, experience_years) do
    base = base_minutes(req, graph)
    {discount, from, note} = best_transfer(graph, req.key, levels)
    factor = experience_factor(experience_years)
    minutes = round(base * (1 - discount) * factor)

    %Estimate{
      minutes: minutes,
      base_minutes: round(base),
      discount: discount,
      transfer_from: from,
      transfer_note: note,
      experience_factor: factor,
      skip?: minutes < @skip_below_minutes
    }
  end

  defp base_minutes(req, graph) do
    complexity =
      case Graph.skill(graph, req.key) do
        {:ok, skill} -> skill.complexity
        :error -> 1.0
      end

    hours =
      @band_hours
      |> Enum.slice(req.current, max(req.target - req.current, 0))
      |> Enum.sum()

    hours * 60 * complexity
  end

  defp best_transfer(graph, key, levels) do
    graph
    |> Graph.affinities_to(key)
    |> Enum.map(fn aff -> {aff.factor * Map.get(levels, aff.from, 0) / 4, aff} end)
    |> Enum.filter(fn {d, _} -> d > 0 end)
    |> Enum.max_by(&elem(&1, 0), fn -> nil end)
    |> case do
      nil -> {0.0, nil, nil}
      {d, aff} -> {min(d, @discount_cap), aff.from, aff.note}
    end
  end

  defp experience_factor(nil), do: 1.0
  defp experience_factor(years) when years < 1, do: 1.2
  defp experience_factor(years) when years < 3, do: 1.0
  defp experience_factor(years) when years <= 7, do: 0.9
  defp experience_factor(_years), do: 0.85
end
