defmodule Uform.Planning.EstimatorTest do
  use ExUnit.Case, async: true

  alias Uform.Planning.{Estimate, Estimator, Requirement}
  alias Uform.Skills.{Affinity, Graph, Skill}

  doctest Estimator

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

  test "nil years means experience doesn't apply" do
    est = Estimator.estimate(req(0, 1), graph(), %{}, nil)

    assert est.experience_factor == 1.0
    assert est.minutes == est.base_minutes
  end

  test "experience factor boundaries at exactly 1, 3 and 7 years" do
    f = fn years -> Estimator.estimate(req(0, 1), graph(), %{}, years).experience_factor end
    assert f.(1) == 1.0
    assert f.(3) == 0.9
    assert f.(7) == 0.9
    assert f.(7.5) == 0.85
  end

  test "skips below 30 minutes but not at exactly 30" do
    # 120 base minutes x complexity: 0.25 -> 30, 0.2417 -> 29
    at = Graph.from_parts([%Skill{key: "b", name: "B", category: "x", complexity: 0.25}], [], [])

    below =
      Graph.from_parts([%Skill{key: "b", name: "B", category: "x", complexity: 0.2417}], [], [])

    assert %Estimate{minutes: 30, skip?: false} = Estimator.estimate(req(0, 1), at, %{}, 2)
    assert %Estimate{minutes: 29, skip?: true} = Estimator.estimate(req(0, 1), below, %{}, 2)
    assert Estimator.skip_below_minutes() == 30
  end

  test "caps a scaled discount that exceeds 0.6 only via a factor above the cap" do
    # factor 0.6 is the catalog maximum, so a raw 0.9 factor must still clamp at 0.6
    big = Graph.from_parts([], [], [%Affinity{from: "a", to: "b", factor: 0.9, note: "n"}])
    est = Estimator.estimate(req(0, 2), big, %{"a" => 4}, 2)
    assert_in_delta est.discount, 0.6, 1.0e-9
    assert est.minutes == 240
  end

  test "an unknown skill uses complexity 1.0" do
    est = Estimator.estimate(req(0, 1), Graph.from_parts([], [], []), %{}, 2)
    assert est.minutes == 120
  end
end
