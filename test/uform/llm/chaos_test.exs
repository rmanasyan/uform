defmodule Uform.LLM.ChaosTest do
  use ExUnit.Case, async: true

  import Mox

  alias Uform.Coach.{GoalInterpretation, StepSyllabus, TransferNotes}
  alias Uform.LLM.{Chaos, Error, Fake, Mock, Request}
  alias Uform.Skills.{Catalog, Graph}

  setup :verify_on_exit!

  @graph Graph.new(Catalog.dev())

  defp user_id, do: Ecto.UUID.generate()

  defp request(kind, user_id) do
    %Request{kind: kind, system: "s", prompt: "p", schema: %{}, max_tokens: 10, user_id: user_id}
  end

  test "faults/0 lists every fault, :none first" do
    assert Chaos.faults() ==
             [:none, :timeout, :rate_limited, :overloaded, :malformed_json, :off_graph, :refusal]
  end

  test "a user's fault defaults to :none and can be set" do
    id = user_id()
    assert Chaos.fault(id) == :none
    assert :ok = Chaos.put_fault(id, :refusal)
    assert Chaos.fault(id) == :refusal
    assert :ok = Chaos.put_fault(id, :none)
    assert Chaos.fault(id) == :none
  end

  test ":none delegates to the configured adapter" do
    id = user_id()

    expect(Mock, :complete, fn %Request{kind: :interpret_goal} ->
      Fake.complete(request(:interpret_goal, id))
    end)

    assert {:ok, %{json: %{"skills" => _}}} = Chaos.complete(request(:interpret_goal, id))
  end

  test "a request without a user delegates too" do
    expect(Mock, :complete, fn _ -> {:error, Error.new(:unavailable)} end)
    assert {:error, %Error{reason: :unavailable}} = Chaos.complete(request(:interpret_goal, nil))
  end

  test "each fault gives its error" do
    id = user_id()

    for {fault, reason} <- [
          rate_limited: :rate_limited,
          overloaded: :overloaded,
          refusal: :refused,
          malformed_json: :invalid_output
        ] do
      Chaos.put_fault(id, fault)
      assert {:error, %Error{reason: ^reason}} = Chaos.complete(request(:transfer_notes, id))
    end
  end

  test ":refusal carries the chaos category" do
    id = user_id()
    Chaos.put_fault(id, :refusal)

    assert {:error, %Error{reason: :refused, detail: "chaos"}} =
             Chaos.complete(request(:transfer_notes, id))
  end

  # The hold is bounded (the deadline plus a second, 1.5 s under the test
  # config), so a call whose caller left still ends instead of leaking.
  test ":timeout holds past the deadline, then gives a chaos-tagged timeout" do
    id = user_id()
    Chaos.put_fault(id, :timeout)
    hold = Application.fetch_env!(:uform, :llm)[:timeout_ms] + 1_000

    started = System.monotonic_time(:millisecond)

    assert {:error, %Error{reason: :timeout, detail: {:chaos, :timeout}, model: "chaos"} = error} =
             Chaos.complete(request(:transfer_notes, id))

    elapsed = System.monotonic_time(:millisecond) - started
    assert elapsed >= hold
    assert elapsed < hold + 500
    refute Error.melts?(error)
  end

  test "every injected outcome names the chaos model" do
    id = user_id()

    for fault <- [:rate_limited, :overloaded, :malformed_json, :refusal] do
      Chaos.put_fault(id, fault)
      assert {:error, %Error{model: "chaos"}} = Chaos.complete(request(:transfer_notes, id))
    end

    Chaos.put_fault(id, :off_graph)
    assert {:ok, %{model: "chaos"}} = Chaos.complete(request(:interpret_goal, id))
  end

  test ":off_graph gives an interpret_goal answer the parse rejects" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)
    assert {:ok, response} = Chaos.complete(request(:interpret_goal, id))
    assert Enum.all?(response.json["skills"], &(&1["key"] == "cobol-on-mars"))
    assert {:error, _} = GoalInterpretation.parse(response.json, @graph)
  end

  test ":off_graph gives transfer notes the parse rejects" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)
    assert {:ok, response} = Chaos.complete(request(:transfer_notes, id))
    assert Enum.all?(response.json["carries_over"], &(&1["from"] == "cobol-on-mars"))
    assert {:error, _} = TransferNotes.parse(response.json, ["reactjs", "javascript"])
  end

  test ":off_graph swaps step_syllabus carry keys" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)
    assert {:ok, response} = Chaos.complete(request(:step_syllabus, id))
    carries = Enum.map(response.json["topics"], & &1["carry"])
    assert Enum.any?(carries, &(&1["from"] == "cobol-on-mars"))
    assert Enum.all?(carries, &(&1["from"] in ["cobol-on-mars", "none"]))
    assert {:error, _} = StepSyllabus.parse(response.json, ["reactjs", "javascript"])
  end

  test ":off_graph on other kinds behaves as malformed JSON" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)

    assert {:error, %Error{reason: :invalid_output}} =
             Chaos.complete(request(:explain_replan, id))
  end

  test ":off_graph on topic_cards is malformed output" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)

    assert {:error, %Error{reason: :invalid_output}} =
             Chaos.complete(request(:topic_cards, id))
  end

  test "one user's fault leaves another user's call reaching the inner adapter" do
    a = user_id()
    b = user_id()
    Chaos.put_fault(a, :overloaded)
    expect(Mock, :complete, fn _ -> {:error, Error.new(:unavailable)} end)

    assert {:error, %Error{reason: :overloaded}} = Chaos.complete(request(:transfer_notes, a))
    assert {:error, %Error{reason: :unavailable}} = Chaos.complete(request(:transfer_notes, b))
  end

  test "chaos errors never melt the circuit, real ones still do" do
    id = user_id()

    for fault <- [:rate_limited, :overloaded] do
      Chaos.put_fault(id, fault)

      assert {:error, %Error{detail: {:chaos, {status, _type}}} = error} =
               Chaos.complete(request(:transfer_notes, id))

      assert status in [429, 529]
      refute Error.melts?(error)
    end

    assert Error.melts?(Error.new(:overloaded, detail: {529, "overloaded_error"}))
  end

  test "chaos responses count no tokens" do
    id = user_id()
    Chaos.put_fault(id, :off_graph)

    assert {:ok, %{input_tokens: 0, output_tokens: 0}} =
             Chaos.complete(request(:interpret_goal, id))
  end
end
