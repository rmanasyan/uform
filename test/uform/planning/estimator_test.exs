defmodule Uform.Planning.EstimatorTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.{Estimate, Estimator, Requirement}
  alias Uform.Skills.{Affinity, Graph, Skill}

  defp graph(factor \\ 0.4) do
    Graph.from_parts(
      [
        %Skill{key: "a", name: "A", category: "x", origin: :kit},
        %Skill{key: "b", name: "B", category: "x", origin: :kit}
      ],
      [],
      [%Affinity{from: "a", to: "b", factor: factor, note: "a helps b"}]
    )
  end

  defp req(current, target),
    do: %Requirement{
      key: "b",
      current: current,
      target: target,
      importance: :core,
      reasons: [:goal]
    }

  test "applies bands, transfer and experience" do
    est = Estimator.estimate(req(0, 2), graph(), %{"a" => 4}, 6)

    assert %Estimate{minutes: 324, base_minutes: 600, transfer_from: "a", skip?: false} = est
    assert est.transfer_note == "a helps b"
    assert_in_delta est.discount, 0.4, 1.0e-9
    assert_in_delta est.experience_factor, 0.9, 1.0e-9
  end

  test "caps the discount at 0.6" do
    est = Estimator.estimate(req(0, 2), graph(0.6), %{"a" => 4}, 2)
    assert_in_delta est.discount, 0.6, 1.0e-9
    assert est.minutes == 240

    big = Graph.from_parts([], [], [%Affinity{from: "a", to: "b", factor: 0.9, note: "n"}])
    assert_in_delta Estimator.estimate(req(0, 2), big, %{"a" => 4}, 2).discount, 0.6, 1.0e-9
  end

  test "no transfer when the source skill is unknown" do
    est = Estimator.estimate(req(0, 2), graph(), %{}, 2)
    assert est.discount == 0.0
    assert est.transfer_from == nil
    assert est.transfer_note == nil
    assert est.minutes == 600
  end

  test "flags steps under 30 minutes as skipped" do
    assert Estimator.estimate(req(2, 2), graph(), %{}, 2).skip?
  end

  test "experience factor table" do
    f = fn years -> Estimator.estimate(req(0, 1), graph(), %{}, years).experience_factor end
    assert f.(0.5) == 1.2
    assert f.(2) == 1.0
    assert f.(5) == 0.9
    assert f.(10) == 0.85
  end
end
