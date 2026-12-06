defmodule Uform.Coach.SamplesTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.Samples
  alias Uform.LLM.Response

  @recorded Path.expand("../../../priv/llm_fixtures/recorded", __DIR__)

  @limits %{
    interpret_goal: 2048,
    transfer_notes: 3000,
    step_syllabus: 2048,
    topic_cards: 2048,
    explain_replan: 1024,
    readiness_questions: 2048,
    readiness_grade: 2048,
    draft_domain_pack: 4096
  }

  test "every sample has no user and the PRD's token limit" do
    for request <- Samples.all() do
      assert request.user_id == nil
      assert request.max_tokens == Map.fetch!(@limits, request.kind)
    end
  end

  test "the samples cover the kinds with a builder, once each" do
    kinds = Enum.map(Samples.all(), & &1.kind)
    assert kinds == Enum.uniq(kinds)
    assert :interpret_goal in kinds
    assert :transfer_notes in kinds
    assert :readiness_questions in kinds
    assert :readiness_grade in kinds
    assert :draft_domain_pack in kinds
  end

  test "the transfer_notes sample is Alex's liveview step" do
    request = Enum.find(Samples.all(), &(&1.kind == :transfer_notes))
    assert request.prompt =~ "Phoenix LiveView"
    assert request.prompt =~ "reactjs"
  end

  test "the step_syllabus sample is Alex's liveview step with its session count" do
    request = Enum.find(Samples.all(), &(&1.kind == :step_syllabus))
    assert request.prompt =~ "Phoenix LiveView"
    assert request.prompt =~ ~r/Sessions: \d+ of 20 minutes/
  end

  test "the topic_cards sample asks for topic 0, batch 0 of the fixture syllabus" do
    request = Enum.find(Samples.all(), &(&1.kind == :topic_cards))
    assert request.prompt =~ "Function components and assigns"
    assert request.prompt =~ "20 minutes"
  end

  # `mix uform.llm.record` writes a file only when the answer parses. Every
  # kind has recorded, so a missing file fails.
  @required [
    :interpret_goal,
    :transfer_notes,
    :explain_replan,
    :readiness_questions,
    :readiness_grade
  ]

  test "every kind that recorded still has its recording" do
    for kind <- @required do
      assert File.exists?(path(kind)), "no recording for #{kind}: run mix uform.llm.record"
    end
  end

  test "each recorded fixture parses through its sample's parse" do
    recorded =
      for request <- Samples.all(),
          request.kind in @required or File.exists?(path(request.kind)),
          do: request

    assert @required -- Enum.map(recorded, & &1.kind) == []

    for request <- recorded do
      body = request.kind |> path() |> File.read!() |> Jason.decode!()

      assert {:ok, %Response{json: json}} = Response.from_api(body)
      assert {:ok, _value} = request.parse.(json), "#{request.kind} did not parse"
    end
  end

  test "recorded fixtures hold only the sanitized keys" do
    for file <- Path.wildcard(Path.join(@recorded, "*.json")) do
      body = file |> File.read!() |> Jason.decode!()
      assert body == Samples.sanitize(body), "#{file} was not sanitized"
    end
  end

  defp path(kind), do: Path.join(@recorded, "#{kind}.json")

  describe "sanitize/1" do
    test "keeps only the model, stop reason, text blocks and token counts" do
      body = %{
        "id" => "msg_01SECRET",
        "type" => "message",
        "role" => "assistant",
        "model" => "claude-opus-5-5",
        "stop_reason" => "end_turn",
        "request_id" => "req_123",
        "content" => [
          %{"type" => "thinking", "thinking" => "hmm", "signature" => "sig"},
          %{"type" => "fallback", "from" => "a", "to" => "b"},
          %{"type" => "text", "text" => "{}", "citations" => nil, "id" => "blk"}
        ],
        "usage" => %{
          "input_tokens" => 10,
          "output_tokens" => 5,
          "service_tier" => "standard",
          "cache_read_input_tokens" => 0
        }
      }

      assert Samples.sanitize(body) == %{
               "model" => "claude-opus-5-5",
               "stop_reason" => "end_turn",
               "content" => [%{"type" => "text", "text" => "{}"}],
               "usage" => %{"input_tokens" => 10, "output_tokens" => 5}
             }
    end
  end
end
