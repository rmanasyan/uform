defmodule Uform.Planning do
  @moduledoc """
  The planning pipeline in one pure call: gap analysis, an ordered plan,
  and a schedule at every pace.

  Callers gather a learner's data first (levels, goal targets, exclusions,
  availability, and a graph with their custom skills merged in by
  `Uform.Skills.Graph.put_skills/4`), then call `build/1`. `mix uform.plan`
  does the same for a demo persona. Like every module under
  `Uform.Planning`, it does no IO and holds no state.
  """

  alias Uform.Planning.{Availability, GapAnalysis, Outcome, Planner, Scheduler, Target}
  alias Uform.Skills.Graph

  @type input :: %{
          required(:graph) => Graph.t(),
          required(:levels) => %{String.t() => 0..4},
          required(:experience_years) => number() | nil,
          required(:targets) => [Target.t()],
          required(:availability) => Availability.t(),
          required(:from) => Date.t(),
          optional(:excluded) => MapSet.t(String.t())
        }

  @doc """
  Plans `input` end to end:

    1. `Uform.Planning.GapAnalysis.analyze/4` compares `targets` and their
       prerequisites with `levels`, leaving out the `excluded` keys
       (default: none);
    2. `Uform.Planning.Planner.plan/4` estimates the gaps with
       `experience_years` (`nil` when experience doesn't apply) and orders
       them;
    3. `Uform.Planning.Scheduler.compare_paces/3` schedules the plan's steps
       from `from` at every pace; `availability.pace` marks the learner's
       own choice and `availability.deadline` drives the suggestions.

  Returns `{:error, {:cycle, keys}}` when prerequisites (in practice, custom
  ones) form a cycle.
  """
  @spec build(input()) :: {:ok, Outcome.t()} | {:error, {:cycle, [String.t()]}}
  def build(
        %{
          graph: %Graph{} = graph,
          levels: levels,
          experience_years: experience_years,
          targets: targets,
          availability: %Availability{} = availability,
          from: %Date{} = from
        } = input
      ) do
    excluded = Map.get(input, :excluded, MapSet.new())
    analysis = GapAnalysis.analyze(graph, levels, targets, excluded)

    with {:ok, plan} <- Planner.plan(analysis, graph, levels, experience_years) do
      paces = Scheduler.compare_paces(plan.steps, availability, from)
      {:ok, %Outcome{analysis: analysis, plan: plan, paces: paces}}
    end
  end
end
