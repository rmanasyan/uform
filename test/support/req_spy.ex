defmodule Uform.ReqSpy do
  @moduledoc """
  A Req adapter for tests that check the options Req was given, which a
  `Req.Test` plug can't see (a plug runs in the test process, where no
  receive timeout applies). Pass it as `req_options: [adapter: Uform.ReqSpy]`:
  it sends `{:req_spy, request}` to the calling process and answers 200 with a
  Messages API body whose text is an empty JSON object.
  """

  @doc "Reports `request` to the calling process and answers with an empty JSON object."
  @spec run(Req.Request.t()) :: {Req.Request.t(), Req.Response.t()}
  def run(%Req.Request{} = request) do
    send(self(), {:req_spy, request})

    body = %{
      "model" => "claude-test",
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => "{}"}],
      "usage" => %{"input_tokens" => 0, "output_tokens" => 0}
    }

    {request, Req.Response.new(status: 200, body: body)}
  end
end
