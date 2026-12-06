defmodule Uform.LLMTest do
  use Uform.DataCase, async: true

  import ExUnit.CaptureLog
  import Mox

  alias Uform.LLM
  alias Uform.LLM.{Call, Error, Mock, Request, Response, Usage}

  setup :verify_on_exit!

  defp config, do: Application.fetch_env!(:uform, :llm)

  defp request(attrs \\ []) do
    struct!(
      %Request{
        kind: :interpret_goal,
        system: "sys",
        prompt: "hi",
        schema: %{"type" => "object"},
        max_tokens: 100,
        parse: fn json -> {:ok, {:wrapped, json}} end
      },
      attrs
    )
  end

  defp response(attrs \\ []) do
    struct!(
      %Response{json: %{"x" => 1}, model: "claude-test", input_tokens: 10, output_tokens: 5},
      attrs
    )
  end

  defp user_id, do: Uform.AccountsFixtures.user_fixture().id

  defp rows, do: Repo.all(from c in Call, order_by: c.inserted_at)

  test "a good answer is parsed and logged" do
    uid = user_id()
    expect(Mock, :complete, fn _ -> {:ok, response()} end)

    assert {:ok, %Response{value: {:wrapped, %{"x" => 1}}}} = LLM.ask(request(user_id: uid))

    assert [row] = rows()
    assert row.kind == :interpret_goal
    assert row.user_id == uid
    assert row.model == "claude-test"
    assert {row.input_tokens, row.output_tokens} == {10, 5}
    assert row.outcome == :ok
    assert row.error_reason == nil
  end

  test "an answer that fails parse is invalid_output" do
    expect(Mock, :complete, fn _ -> {:ok, response()} end)

    assert {:error, %Error{reason: :invalid_output}} =
             LLM.ask(request(parse: fn _ -> {:error, :nope} end))

    assert [row] = rows()
    assert row.outcome == :error
    assert row.error_reason == :invalid_output
    assert {row.input_tokens, row.output_tokens, row.model} == {10, 5, "claude-test"}
  end

  test "adapter errors are logged with their reason and tokens" do
    expect(Mock, :complete, fn _ ->
      {:error, Error.new(:max_tokens, model: "claude-test", input_tokens: 7, output_tokens: 100)}
    end)

    assert {:error, %Error{reason: :max_tokens}} = LLM.ask(request())
    assert [%{error_reason: :max_tokens, output_tokens: 100, outcome: :error}] = rows()
  end

  test "over budget makes no call" do
    budget = config()[:daily_token_budget]
    now = DateTime.utc_now()
    yesterday = DateTime.add(now, -2, :day)

    {:ok, _} =
      Usage.record(%{kind: :interpret_goal, outcome: :ok, input_tokens: budget})

    {:ok, _} =
      Usage.record(%{
        kind: :interpret_goal,
        outcome: :ok,
        input_tokens: 999_999,
        inserted_at: yesterday
      })

    expect(Mock, :complete, 0, fn _ -> flunk("must not be called") end)

    assert {:error, %Error{reason: :budget_exceeded}} = LLM.ask(request())

    assert [_, _, %{error_reason: :budget_exceeded, input_tokens: 0, output_tokens: 0}] =
             rows() |> Enum.sort_by(&(&1.error_reason != nil))
  end

  test "a hung adapter times out" do
    expect(Mock, :complete, fn _ ->
      receive do
        :never -> :ok
      end
    end)

    started = System.monotonic_time(:millisecond)
    assert {:error, %Error{reason: :timeout}} = LLM.ask(request())
    assert System.monotonic_time(:millisecond) - started < config()[:timeout_ms] + 400

    assert [%{error_reason: :timeout, outcome: :error}] = rows()
  end

  test "a request with its own deadline times out on it, not on the configured one" do
    expect(Mock, :complete, fn _ ->
      receive do
        :never -> :ok
      end
    end)

    started = System.monotonic_time(:millisecond)
    assert {:error, %Error{reason: :timeout}} = LLM.ask(request(timeout_ms: 50))
    assert System.monotonic_time(:millisecond) - started < config()[:timeout_ms] - 100

    assert [%{error_reason: :timeout, outcome: :error}] = rows()
  end

  test "a crashing adapter is unavailable" do
    expect(Mock, :complete, fn _ -> raise "boom" end)

    capture_log(fn ->
      assert {:error, %Error{reason: :unavailable}} = LLM.ask(request())
    end)

    assert [%{error_reason: :unavailable, outcome: :error}] = rows()
  end

  test "a parse function that raises is invalid_output" do
    expect(Mock, :complete, fn _ -> {:ok, response()} end)

    assert {:error, %Error{reason: :invalid_output}} =
             LLM.ask(request(parse: fn _ -> raise "bad" end))

    assert [%{error_reason: :invalid_output}] = rows()
  end

  test "telemetry reports outcome and tokens" do
    id = "llm-telemetry-#{System.unique_integer()}"
    test = self()

    :telemetry.attach(
      id,
      [:uform, :llm, :call, :stop],
      fn _event, measurements, meta, _ -> send(test, {:stop, measurements, meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)

    expect(Mock, :complete, fn _ -> {:ok, response()} end)
    assert {:ok, _} = LLM.ask(request())

    assert_receive {:stop, %{input_tokens: 10, output_tokens: 5, duration: _},
                    %{kind: :interpret_goal, outcome: :ok, reason: nil, model: "claude-test"}}
  end

  test "telemetry carries the reason of a failure" do
    id = "llm-telemetry-#{System.unique_integer()}"
    test = self()

    :telemetry.attach(
      id,
      [:uform, :llm, :call, :stop],
      fn _event, _m, meta, _ -> send(test, {:stop, meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)

    expect(Mock, :complete, fn _ -> {:error, Error.new(:overloaded)} end)
    assert {:error, _} = LLM.ask(request())
    assert_receive {:stop, %{outcome: :error, reason: :overloaded}}
  end

  test "chaos_enabled?/0 reads the config" do
    assert LLM.chaos_enabled?() == (config()[:chaos_enabled] == true)
  end
end
