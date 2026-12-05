defmodule Uform.Planning.StepTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.Step

  doctest Step

  defp step(minutes, status) do
    %Step{
      key: "k#{minutes}",
      name: "K",
      from: 0,
      to: 1,
      minutes: minutes,
      base_minutes: minutes,
      importance: :core,
      status: status
    }
  end

  test "pending_minutes/1 sums pending steps only" do
    steps = [step(60, :done), step(90, :pending), step(20, :skipped), step(45, :pending)]
    assert Step.pending_minutes(steps) == 135
    assert Step.pending_minutes([]) == 0
  end
end
