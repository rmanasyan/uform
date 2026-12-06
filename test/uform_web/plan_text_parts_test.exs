defmodule UformWeb.PlanTextPartsTest do
  @moduledoc """
  PlanText's skip copy in one place (M3.5 fix wave, S3 and S4): the reason
  as parts a screen can colour, the sentence built from them, and the
  Skipped group's lede for each mix of who skipped the steps.
  """
  use ExUnit.Case, async: true

  alias Uform.Paths.PathStep
  alias Uform.Planning.Estimator
  alias UformWeb.{Format, PlanText}

  @names %{"reactjs" => "React.js"}
  @under Estimator.skip_below_minutes() |> Format.duration() |> String.replace(" ", "\u00A0")

  # A learner's skip keeps its position; the planner's has none.
  defp yours, do: %PathStep{status: :skipped, position: 3, discount: 0.0}
  defp planners, do: %PathStep{status: :skipped, position: nil, discount: 0.0}

  describe "skipped_lede/1" do
    test "says you skipped them when every step is yours" do
      assert PlanText.skipped_lede([yours(), yours()]) ==
               "You skipped these. Restore one to plan it again."
    end

    test "names the threshold when the planner skipped every step" do
      assert PlanText.skipped_lede([planners()]) ==
               "Each comes to under #{@under} of study, so uform leaves it out."
    end

    test "says both when the steps are mixed" do
      assert PlanText.skipped_lede([yours(), planners()]) ==
               "You skipped some; the rest come to under #{@under} of study."
    end
  end

  describe "skipped_reason_parts/2" do
    test "splits a transfer into its saving, its skill and the rest" do
      step = %{planners() | discount: 0.35, transfer_from: "reactjs"}

      assert PlanText.skipped_reason_parts(step, @names) ==
               {:transfer, 0.35, "React.js", " leaves under #{@under}."}

      assert PlanText.skipped_reason(step, @names) == "−35% from React.js leaves under #{@under}."
    end

    test "gives any other reason as text" do
      assert PlanText.skipped_reason_parts(yours(), @names) == {:text, "You skipped it."}

      assert PlanText.skipped_reason_parts(planners(), @names) ==
               {:text, "Under #{@under} of study, so uform skips it."}
    end
  end
end
