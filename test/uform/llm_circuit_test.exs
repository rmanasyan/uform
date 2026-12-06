defmodule Uform.LLMCircuitTest do
  # Switches the global circuit on, so it must not run beside other tests.
  use Uform.DataCase, async: false

  import Mox

  alias Uform.LLM
  alias Uform.LLM.{Circuit, Error, Mock, Request, Response}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    original = Application.fetch_env!(:uform, :llm)
    Application.put_env(:uform, :llm, Keyword.put(original, :circuit, true))
    Circuit.reset(:uform_llm)

    on_exit(fn ->
      Application.put_env(:uform, :llm, original)
      Circuit.reset(:uform_llm)
    end)
  end

  defp request do
    %Request{kind: :interpret_goal, system: "s", prompt: "p", schema: %{}, max_tokens: 10}
  end

  test "three overloads open the circuit; invalid answers don't" do
    expect(Mock, :complete, 3, fn _ -> {:error, Error.new(:overloaded)} end)
    for _ <- 1..3, do: assert({:error, %Error{reason: :overloaded}} = LLM.ask(request()))

    assert {:error, %Error{reason: :circuit_open}} = LLM.ask(request())
    assert Enum.any?(Repo.all(Uform.LLM.Call), &(&1.error_reason == :circuit_open))

    Circuit.reset(:uform_llm)
    expect(Mock, :complete, 4, fn _ -> {:ok, %Response{json: %{}}} end)
    bad = %{request() | parse: fn _ -> {:error, :bad} end}
    for _ <- 1..3, do: assert({:error, %Error{reason: :invalid_output}} = LLM.ask(bad))

    assert {:error, %Error{reason: :invalid_output}} = LLM.ask(bad)
  end
end
