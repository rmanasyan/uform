defmodule Uform.Coach.TextTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.Text

  test "short text is unchanged" do
    assert Text.clamp("Build a counter.", 280) == "Build a counter."
    assert Text.clamp(String.duplicate("a", 40), 40) == String.duplicate("a", 40)
  end

  test "a cut lands on the last sentence end and says it cut" do
    text = "First do this thing now. Then do the other thing after it. And a third that runs on"
    clamped = Text.clamp(text, 60)

    assert clamped == "First do this thing now. Then do the other thing after it.…"
    assert String.length(clamped) <= 60
  end

  test "without a usable sentence end it cuts at a word boundary" do
    text = "scale the Deployment to three replicas and watch the rollout finish cleanly"
    clamped = Text.clamp(text, 40)

    assert clamped == "scale the Deployment to three replicas…"
    assert String.length(clamped) <= 40
  end

  test "an early sentence end is skipped for a fuller cut at a word" do
    text = "Do it. then scale the Deployment to three replicas and watch the rollout"
    assert Text.clamp(text, 50) == "Do it. then scale the Deployment to three…"
  end

  test "text with no spaces is cut hard to the limit" do
    clamped = Text.clamp(String.duplicate("a", 300), 280)
    assert String.length(clamped) == 280
    assert String.ends_with?(clamped, "…")
  end

  test "never ends mid-word" do
    clamped =
      Text.clamp("Run mix new calc, then add a function and test it with ExUnit today", 36)

    assert clamped == "Run mix new calc, then add a…"
  end
end
