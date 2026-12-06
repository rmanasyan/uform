defmodule Uform.LLMThrottleTest do
  # Switches the global limit and the circuit, so it must not run beside other tests.
  use Uform.DataCase, async: false

  import Mox

  alias Uform.LLM
  alias Uform.LLM.{Call, Circuit, Error, Mock, Request, Response}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    limits = Application.fetch_env!(:uform, :rate_limits)
    llm = Application.fetch_env!(:uform, :llm)
    Application.put_env(:uform, :rate_limits, Keyword.put(limits, :llm, {1, :timer.minutes(10)}))
    Application.put_env(:uform, :llm, Keyword.put(llm, :circuit, true))
    Circuit.reset(:uform_llm)

    on_exit(fn ->
      Application.put_env(:uform, :rate_limits, limits)
      Application.put_env(:uform, :llm, llm)
      Circuit.reset(:uform_llm)
    end)
  end

  defp request(user_id) do
    %Request{
      kind: :interpret_goal,
      system: "s",
      prompt: "p",
      schema: %{},
      max_tokens: 10,
      user_id: user_id
    }
  end

  defp user_id, do: Uform.AccountsFixtures.user_fixture().id

  test "a learner's second call in the window is throttled, logged, and leaves the circuit closed" do
    uid = user_id()
    expect(Mock, :complete, fn _ -> {:ok, %Response{json: %{}}} end)

    assert {:ok, _} = LLM.ask(request(uid))
    assert {:error, %Error{reason: :throttled}} = LLM.ask(request(uid))

    assert [%Call{outcome: :error, error_reason: :throttled}] =
             Repo.all(from c in Call, where: c.error_reason == :throttled)

    assert Circuit.ask(:uform_llm) == :ok
    refute Error.melts?(Error.new(:throttled))
  end

  test "another learner is unaffected" do
    expect(Mock, :complete, 2, fn _ -> {:ok, %Response{json: %{}}} end)

    assert {:ok, _} = LLM.ask(request(user_id()))
    assert {:ok, _} = LLM.ask(request(user_id()))
  end

  test "a call with no user is never throttled" do
    expect(Mock, :complete, 2, fn _ -> {:ok, %Response{json: %{}}} end)

    assert {:ok, _} = LLM.ask(request(nil))
    assert {:ok, _} = LLM.ask(request(nil))
  end

  test "with the limit off nothing is throttled" do
    limits = Application.fetch_env!(:uform, :rate_limits)
    Application.put_env(:uform, :rate_limits, Keyword.put(limits, :llm, nil))
    uid = user_id()
    expect(Mock, :complete, 2, fn _ -> {:ok, %Response{json: %{}}} end)

    assert {:ok, _} = LLM.ask(request(uid))
    assert {:ok, _} = LLM.ask(request(uid))
  end
end
