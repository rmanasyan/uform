defmodule UformWeb.LLMDashboardPageTest do
  use Uform.DataCase, async: true

  alias Uform.LLM.Usage
  alias UformWeb.LLMDashboardPage

  defp rec(attrs) do
    {:ok, call} =
      Usage.record(Map.merge(%{kind: :transfer_notes, outcome: :ok, model: "m"}, attrs))

    call
  end

  defp params(overrides) do
    Map.merge(%{limit: 50, sort_by: :inserted_at, sort_dir: :desc, search: nil}, overrides)
  end

  describe "fetch_calls/2" do
    test "returns the newest rows up to the limit, with the total and no user id" do
      now = DateTime.utc_now()

      for n <- 1..3 do
        rec(%{latency_ms: n, inserted_at: DateTime.add(now, -n, :minute)})
      end

      {rows, total} = LLMDashboardPage.fetch_calls(params(%{limit: 2}), node())

      assert total == 3
      assert Enum.map(rows, & &1.latency_ms) == [1, 2]

      for row <- rows do
        refute Map.has_key?(row, :user_id)

        assert Map.keys(row) |> Enum.sort() ==
                 Enum.sort(
                   ~w(kind model outcome error_reason latency_ms input_tokens output_tokens inserted_at)a
                 )
      end
    end

    test "sorts by a whitelisted column in either direction" do
      rec(%{latency_ms: 30})
      rec(%{latency_ms: 10})
      rec(%{latency_ms: 20})

      {asc, _} =
        LLMDashboardPage.fetch_calls(params(%{sort_by: :latency_ms, sort_dir: :asc}), node())

      assert Enum.map(asc, & &1.latency_ms) == [10, 20, 30]

      {desc, _} =
        LLMDashboardPage.fetch_calls(params(%{sort_by: :latency_ms, sort_dir: :desc}), node())

      assert Enum.map(desc, & &1.latency_ms) == [30, 20, 10]
    end

    test "an unknown sort column falls back to newest first" do
      rec(%{latency_ms: 1})

      assert {[%{latency_ms: 1}], 1} =
               LLMDashboardPage.fetch_calls(params(%{sort_by: :user_id}), node())
    end
  end

  test "the page names itself LLM" do
    assert {:ok, "LLM"} = LLMDashboardPage.menu_link(%{}, %{})
  end

  test "metrics/0 includes the LLM call metrics" do
    names = UformWeb.Telemetry.metrics() |> Enum.map(& &1.name)

    assert [:llm, :call, :duration] in names
    assert [:llm, :call, :count] in names
    assert [:llm, :call, :failures] in names
    assert [:llm, :call, :input_tokens] in names
    assert [:llm, :call, :output_tokens] in names
  end

  test "the LLM metrics leave out injected chaos calls" do
    llm = Enum.filter(UformWeb.Telemetry.metrics(), &match?([:llm, :call | _], &1.name))
    assert length(llm) == 5

    for metric <- llm do
      refute metric.keep.(%{model: "chaos", outcome: :error}), inspect(metric.name)
      assert metric.keep.(%{model: "claude-opus-5-5", outcome: :error}), inspect(metric.name)
    end
  end
end
