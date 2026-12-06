defmodule Uform.LLMCircuitTest do
  # Switches the global circuit on, so it must not run beside other tests.
  use Uform.DataCase, async: false

  import Mox

  alias Uform.Coach.GoalInterpretation
  alias Uform.LLM
  alias Uform.LLM.{Chaos, Circuit, Error, Mock, Request, Response}
  alias Uform.Skills.{Catalog, Graph}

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

  test "while the circuit is off, failures don't melt it" do
    on = Application.fetch_env!(:uform, :llm)
    Application.put_env(:uform, :llm, Keyword.put(on, :circuit, false))

    expect(Mock, :complete, 3, fn _ -> {:error, Error.new(:overloaded)} end)
    for _ <- 1..3, do: assert({:error, %Error{reason: :overloaded}} = LLM.ask(request()))

    Application.put_env(:uform, :llm, on)
    expect(Mock, :complete, fn _ -> {:ok, %Response{json: %{}}} end)
    assert {:ok, _} = LLM.ask(request())
  end

  test "injected chaos faults never open the circuit" do
    previous = Application.fetch_env!(:uform, :llm)
    Application.put_env(:uform, :llm, Keyword.put(previous, :chaos_enabled, true))
    on_exit(fn -> Application.put_env(:uform, :llm, previous) end)

    id = Uform.AccountsFixtures.user_fixture().id
    on_exit(fn -> Chaos.put_fault(id, :none) end)
    req = %{request() | user_id: id}

    for {fault, reason} <- [
          overloaded: :overloaded,
          rate_limited: :rate_limited,
          timeout: :timeout
        ],
        _ <- 1..3 do
      Chaos.put_fault(id, fault)
      assert {:error, %Error{reason: ^reason}} = LLM.ask(req)
    end

    Chaos.put_fault(id, :none)
    expect(Mock, :complete, fn _ -> {:ok, %Response{json: %{}}} end)
    assert {:ok, _} = LLM.ask(req)
  end

  test "a skill key outside the catalog is an off-catalog invalid answer" do
    expect(Mock, :complete, fn _ ->
      {:ok, %Response{json: %{"skills" => [%{"key" => "cobol-on-mars"}]}}}
    end)

    graph = Graph.new(Catalog.dev())
    req = %{request() | parse: &GoalInterpretation.parse(&1, graph)}

    assert {:error, %Error{reason: :invalid_output, detail: :off_catalog} = error} = LLM.ask(req)
    assert Error.shown_reason(error) == :off_catalog
  end
end
