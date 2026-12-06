defmodule Uform.Coach.LiveTest do
  @moduledoc """
  Smoke test against the real API: each sample request must come back and pass
  its `parse`. It costs a few cents and is excluded from the default run.

  Run it yourself in your own terminal, never from the Claude Code shell:

      ANTHROPIC_API_KEY=... ANTHROPIC_WORKSPACE_ID=... mix test --only live_llm test/uform/coach/live_test.exs
  """

  use ExUnit.Case, async: false

  alias Uform.Coach.Samples
  alias Uform.LLM.{Anthropic, Response}

  @moduletag :live_llm
  @moduletag timeout: 120_000

  test "every sample is answered and parses" do
    key = System.fetch_env!("ANTHROPIC_API_KEY")

    for request <- Samples.all() do
      assert {:ok, %Response{json: json}} =
               Anthropic.complete(request, api_key: key, req_options: []),
             "#{request.kind} failed"

      assert {:ok, _value} = request.parse.(json), "#{request.kind} did not parse"
    end
  end
end
