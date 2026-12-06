defmodule Uform.LLMChaosRowsTest do
  # Switches chaos on for the whole app, so it must not run beside other tests.
  use Uform.DataCase, async: false

  alias Uform.Coach.GoalInterpretation
  alias Uform.LLM
  alias Uform.LLM.{Call, Chaos, Error, Request}
  alias Uform.Skills.{Catalog, Graph}

  setup do
    original = Application.fetch_env!(:uform, :llm)
    Application.put_env(:uform, :llm, Keyword.put(original, :chaos_enabled, true))
    id = Uform.AccountsFixtures.user_fixture().id

    on_exit(fn ->
      Application.put_env(:uform, :llm, original)
      Chaos.put_fault(id, :none)
    end)

    %{user_id: id}
  end

  defp request(user_id) do
    graph = Graph.new(Catalog.dev())

    %Request{
      kind: :interpret_goal,
      system: "s",
      prompt: "p",
      schema: %{},
      max_tokens: 10,
      user_id: user_id,
      parse: &GoalInterpretation.parse(&1, graph)
    }
  end

  test "the row written under each fault names the chaos model", %{user_id: id} do
    faults = [
      timeout: :timeout,
      rate_limited: :rate_limited,
      overloaded: :overloaded,
      malformed_json: :invalid_output,
      off_graph: :invalid_output,
      refusal: :refused
    ]

    for {fault, reason} <- faults do
      Repo.delete_all(Call)
      Chaos.put_fault(id, fault)

      assert {:error, %Error{reason: ^reason}} = LLM.ask(request(id))
      assert [%Call{model: "chaos", error_reason: ^reason, user_id: ^id}] = Repo.all(Call)
    end
  end
end
