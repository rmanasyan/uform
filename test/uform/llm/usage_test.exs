defmodule Uform.LLM.UsageTest do
  use Uform.DataCase, async: true

  alias Uform.LLM.Usage

  defp rec(attrs) do
    {:ok, call} =
      Usage.record(Map.merge(%{kind: :transfer_notes, outcome: :ok, model: "m"}, attrs))

    call
  end

  test "record rejects an unknown kind" do
    assert {:error, %Ecto.Changeset{}} = Usage.record(%{kind: :nope, outcome: :ok})
  end

  test "tokens_on/1 counts only that UTC day" do
    rec(%{input_tokens: 10, output_tokens: 5})

    rec(%{
      input_tokens: 1,
      output_tokens: 1,
      inserted_at: DateTime.add(DateTime.utc_now(), -2, :day)
    })

    assert Usage.tokens_on(Date.utc_today()) == 15
    assert Usage.tokens_on(Date.add(Date.utc_today(), -2)) == 2
    assert Usage.tokens_on(Date.add(Date.utc_today(), 5)) == 0
  end

  test "summary/1 counts failures by reason" do
    rec(%{input_tokens: 10, output_tokens: 5, latency_ms: 100})
    rec(%{outcome: :error, error_reason: :overloaded, latency_ms: 300})
    rec(%{outcome: :error, error_reason: :overloaded})
    rec(%{outcome: :error, error_reason: :timeout})

    assert %{
             calls: 4,
             failures: 3,
             by_reason: %{overloaded: 2, timeout: 1},
             input_tokens: 10,
             output_tokens: 5,
             avg_latency_ms: 200
           } = Usage.summary(Date.utc_today())
  end

  # Chaos rows are faults the learner injected (`model: "chaos"`): the recent
  # calls list them, but they aren't the app's traffic, so the totals skip them.
  test "summary/1 leaves out injected chaos calls" do
    rec(%{input_tokens: 10, output_tokens: 5, latency_ms: 100})
    rec(%{model: nil, latency_ms: 300})
    rec(%{model: "chaos", outcome: :error, error_reason: :timeout, latency_ms: 20_000})
    rec(%{model: "chaos", outcome: :error, error_reason: :invalid_output})

    assert %{calls: 2, failures: 0, by_reason: by, avg_latency_ms: 200} =
             Usage.summary(Date.utc_today())

    assert by == %{}
    assert {_calls, 4} = Usage.list_calls()
  end

  test "summary/1 of an empty day" do
    assert %{calls: 0, failures: 0, by_reason: by, avg_latency_ms: nil} =
             Usage.summary(Date.utc_today())

    assert by == %{}
  end

  test "recent/1 is newest first" do
    old = rec(%{inserted_at: DateTime.add(DateTime.utc_now(), -60, :second)})
    new = rec(%{})
    assert [a, b] = Usage.recent(5)
    assert {a.id, b.id} == {new.id, old.id}
    assert [_] = Usage.recent(1)
  end
end
