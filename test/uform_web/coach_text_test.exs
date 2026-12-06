defmodule UformWeb.CoachTextTest do
  use ExUnit.Case, async: true

  alias Uform.LLM.Error
  alias UformWeb.CoachText

  test "names the reasons the learner is most likely to see" do
    assert CoachText.reason(:timeout) == "AI took too long"
    assert CoachText.reason(:circuit_open) == "AI paused after errors"
    assert CoachText.reason(:bad_request) == "AI unavailable"
    assert CoachText.reason(:max_tokens) == "AI answer was cut off"
  end

  test "every error reason has a text" do
    for reason <- Error.reasons() do
      assert CoachText.reason(reason) =~ "AI"
    end
  end

  describe "adjust/1" do
    test "keep says nothing" do
      assert CoachText.adjust(%{action: :keep, pct: 0, reason: "Fine as it is."}) == nil
    end

    test "shorten says how much and why" do
      assert CoachText.adjust(%{action: :shorten, pct: 20, reason: "You know the basics."}) ==
               "This could take about 20% less: You know the basics."
    end

    test "a shorten of nothing, or with no reason, stays short" do
      assert CoachText.adjust(%{action: :shorten, pct: 0, reason: "x"}) == nil

      assert CoachText.adjust(%{action: :shorten, pct: 10, reason: " "}) ==
               "This could take about 10% less."
    end

    test "skip points at skipping, without a doubled full stop" do
      assert CoachText.adjust(%{action: :skip, pct: 0, reason: "You use it daily."}) ==
               "You may know this already: You use it daily. If so, skip it."

      assert CoachText.adjust(%{action: :skip, pct: 0, reason: nil}) ==
               "You may know this already. If so, skip it."
    end

    test "no adjustment, or an unknown one, says nothing" do
      assert CoachText.adjust(nil) == nil
      assert CoachText.adjust(%{action: :other, pct: 5, reason: "x"}) == nil
    end
  end
end
