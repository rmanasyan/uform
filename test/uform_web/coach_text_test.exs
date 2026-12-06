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
end
