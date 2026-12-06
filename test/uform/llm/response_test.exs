defmodule Uform.LLM.ResponseTest do
  use ExUnit.Case, async: true

  alias Uform.LLM.{Error, Response}

  defp body(stop_reason, content, extra \\ %{}) do
    Map.merge(
      %{
        "model" => "claude-opus-5-4",
        "stop_reason" => stop_reason,
        "content" => content,
        "usage" => %{"input_tokens" => 10, "output_tokens" => 20}
      },
      extra
    )
  end

  test "reads the first text block, skipping thinking and fallback blocks" do
    content = [
      %{"type" => "thinking", "thinking" => "hm"},
      %{"type" => "fallback", "from" => "claude-opus-5-5"},
      %{"type" => "text", "text" => ~s({"a":1})}
    ]

    assert {:ok,
            %Response{
              json: %{"a" => 1},
              model: "claude-opus-5-4",
              input_tokens: 10,
              output_tokens: 20
            }} =
             Response.from_api(body("end_turn", content))
  end

  test "a refusal carries its category" do
    assert {:error, %Error{reason: :refused, detail: "cyber"}} =
             Response.from_api(body("refusal", [], %{"stop_details" => %{"category" => "cyber"}}))
  end

  test "max_tokens is its own reason and keeps usage" do
    content = [%{"type" => "text", "text" => ~s({"carries_over": [)}]

    assert {:error, %Error{reason: :max_tokens, output_tokens: 20, model: "claude-opus-5-4"}} =
             Response.from_api(body("max_tokens", content))
  end

  test "unusable end_turn answers are invalid_output" do
    for content <- [
          [%{"type" => "text", "text" => "not json"}],
          [],
          [%{"type" => "text", "text" => ~s([1,2])}]
        ] do
      assert {:error, %Error{reason: :invalid_output}} =
               Response.from_api(body("end_turn", content))
    end
  end

  test "an unknown stop reason is invalid_output" do
    assert {:error, %Error{reason: :invalid_output}} = Response.from_api(body("pause_turn", []))
  end

  test "Error.melts?/1 is true only for transport-style failures" do
    for r <- [:timeout, :rate_limited, :overloaded, :unavailable],
        do: assert(Error.melts?(Error.new(r)))

    for r <- Error.reasons() -- [:timeout, :rate_limited, :overloaded, :unavailable],
        do: refute(Error.melts?(Error.new(r)))
  end
end
