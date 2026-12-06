defmodule Uform.LLM.AnthropicTest do
  use ExUnit.Case, async: true

  @moduletag :capture_log

  alias Uform.LLM.{Anthropic, Error, Request}

  setup {Req.Test, :verify_on_exit!}

  @schema %{
    "type" => "object",
    "properties" => %{},
    "additionalProperties" => false,
    "required" => []
  }

  defp request do
    %Request{kind: :interpret_goal, system: "sys", prompt: "hi", schema: @schema, max_tokens: 100}
  end

  defp opts(extra \\ []),
    do: Keyword.merge([api_key: "test-key", model: "claude-opus-5-5"], extra)

  defp ok_body do
    %{
      "model" => "claude-opus-5-5",
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => ~s({"a":1})}],
      "usage" => %{"input_tokens" => 1, "output_tokens" => 2}
    }
  end

  defp err(conn, status, type, extra \\ %{}) do
    Req.Test.json(Plug.Conn.put_status(conn, status), %{
      "type" => "error",
      "error" => Map.merge(%{"type" => type, "message" => "m"}, extra)
    })
  end

  test "sends the documented request" do
    Req.Test.expect(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw)

      assert Enum.sort(Map.keys(body)) ==
               ~w(fallbacks max_tokens messages model output_config system)

      assert body["output_config"] == %{
               "effort" => "low",
               "format" => %{"type" => "json_schema", "schema" => @schema}
             }

      assert body["messages"] == [%{"role" => "user", "content" => "hi"}]
      assert body["max_tokens"] == 100
      assert body["fallbacks"] == "default"
      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-key"]
      assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]

      assert Plug.Conn.get_req_header(conn, "anthropic-beta") == [
               "server-side-fallback-2026-07-01"
             ]

      assert conn.request_path == "/v1/messages"
      Req.Test.json(conn, ok_body())
    end)

    assert {:ok, %{json: %{"a" => 1}}} = Anthropic.complete(request(), opts())
  end

  test "sends a request's medium effort" do
    Req.Test.expect(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)

      assert Jason.decode!(raw)["output_config"] == %{
               "effort" => "medium",
               "format" => %{"type" => "json_schema", "schema" => @schema}
             }

      Req.Test.json(conn, ok_body())
    end)

    assert {:ok, _} = Anthropic.complete(%{request() | effort: :medium}, opts())
  end

  test "waits the configured receive timeout, or just under the request's own deadline" do
    opts = opts(receive_timeout_ms: 7_000, req_options: [adapter: Uform.ReqSpy])

    assert {:ok, _} = Anthropic.complete(request(), opts)
    assert_received {:req_spy, %Req.Request{options: %{receive_timeout: 7_000}}}

    assert {:ok, _} = Anthropic.complete(%{request() | timeout_ms: 60_000}, opts)
    assert_received {:req_spy, %Req.Request{options: %{receive_timeout: 58_000}}}
  end

  test "asks for an uncompressed body so the spend-cap check can read it" do
    Req.Test.expect(Anthropic, fn conn ->
      assert Plug.Conn.get_req_header(conn, "accept-encoding") == []
      Req.Test.json(conn, ok_body())
    end)

    assert {:ok, _} = Anthropic.complete(request(), opts())
  end

  test "server_fallback: false sends no beta header and no fallbacks key" do
    Req.Test.expect(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      refute Map.has_key?(Jason.decode!(raw), "fallbacks")
      assert Plug.Conn.get_req_header(conn, "anthropic-beta") == []
      Req.Test.json(conn, ok_body())
    end)

    assert {:ok, _} = Anthropic.complete(request(), opts(server_fallback: false))
  end

  test "sends the workspace header only when a workspace id is set" do
    Req.Test.expect(Anthropic, fn conn ->
      assert Plug.Conn.get_req_header(conn, "anthropic-workspace-id") == ["wrkspc_1"]
      Req.Test.json(conn, ok_body())
    end)

    assert {:ok, _} = Anthropic.complete(request(), opts(workspace_id: "wrkspc_1"))

    for id <- [nil, ""] do
      Req.Test.expect(Anthropic, fn conn ->
        assert Plug.Conn.get_req_header(conn, "anthropic-workspace-id") == []
        Req.Test.json(conn, ok_body())
      end)

      assert {:ok, _} = Anthropic.complete(request(), opts(workspace_id: id))
    end
  end

  test "a 400 logs the API's message but not the key" do
    Req.Test.expect(Anthropic, fn conn ->
      Req.Test.json(Plug.Conn.put_status(conn, 400), %{
        "type" => "error",
        "error" => %{"type" => "invalid_request_error", "message" => "needs a workspace"}
      })
    end)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:error, %Error{reason: :bad_request}} = Anthropic.complete(request(), opts())
      end)

    assert log =~ "status=400"
    assert log =~ "invalid_request_error"
    assert log =~ "needs a workspace"
    refute log =~ "test-key"
  end

  test "retries 429 once and succeeds" do
    Req.Test.expect(Anthropic, fn conn ->
      conn |> Plug.Conn.put_resp_header("retry-after", "0") |> err(429, "rate_limit_error")
    end)

    Req.Test.expect(Anthropic, &Req.Test.json(&1, ok_body()))
    assert {:ok, _} = Anthropic.complete(request(), opts())
  end

  test "a retry-after beyond the cap is not retried, so the fallback shows" do
    Req.Test.expect(Anthropic, fn conn ->
      conn |> Plug.Conn.put_resp_header("retry-after", "60") |> err(429, "rate_limit_error")
    end)

    assert {:error, %Error{reason: :rate_limited}} =
             Anthropic.complete(request(), opts(max_retry_delay_ms: 4_000))
  end

  test "a retry-after within the cap is honoured" do
    Req.Test.expect(Anthropic, fn conn ->
      conn |> Plug.Conn.put_resp_header("retry-after", "0") |> err(529, "overloaded_error")
    end)

    Req.Test.expect(Anthropic, &Req.Test.json(&1, ok_body()))
    assert {:ok, _} = Anthropic.complete(request(), opts(max_retry_delay_ms: 0))
  end

  test "gives up on 529 after two retries" do
    Req.Test.expect(Anthropic, 3, &err(&1, 529, "overloaded_error"))
    assert {:error, %Error{reason: :overloaded}} = Anthropic.complete(request(), opts())
  end

  test "a spend cap is not retried" do
    Req.Test.expect(
      Anthropic,
      &err(&1, 429, "rate_limit_error", %{
        "details" => %{"error_code" => "enforced_spend_limit_reached"}
      })
    )

    assert {:error, %Error{reason: :budget_exceeded}} = Anthropic.complete(request(), opts())
  end

  test "maps single responses by status and error type" do
    cases = [
      {401, "authentication_error", :unauthorized},
      {403, "permission_error", :unauthorized},
      {400, "invalid_request_error", :bad_request},
      {404, "not_found_error", :bad_request},
      {413, "request_too_large", :bad_request},
      {422, "invalid_request_error", :bad_request}
    ]

    for {status, type, reason} <- cases do
      Req.Test.expect(Anthropic, &err(&1, status, type))
      assert {:error, %Error{reason: ^reason}} = Anthropic.complete(request(), opts())
    end
  end

  test "persistent 500s are unavailable and 504s are timeouts" do
    Req.Test.expect(Anthropic, 3, &err(&1, 500, "api_error"))
    assert {:error, %Error{reason: :unavailable}} = Anthropic.complete(request(), opts())

    Req.Test.expect(Anthropic, 3, &err(&1, 504, "timeout_error"))
    assert {:error, %Error{reason: :timeout}} = Anthropic.complete(request(), opts())
  end

  test "a transport timeout is not retried" do
    Req.Test.expect(Anthropic, &Req.Test.transport_error(&1, :timeout))
    assert {:error, %Error{reason: :timeout}} = Anthropic.complete(request(), opts())
  end

  test "other transport errors are unavailable" do
    Req.Test.expect(Anthropic, 3, &Req.Test.transport_error(&1, :econnrefused))
    assert {:error, %Error{reason: :unavailable}} = Anthropic.complete(request(), opts())
  end

  test "maps a stop_reason refusal through Response" do
    Req.Test.expect(Anthropic, fn conn ->
      Req.Test.json(conn, Map.put(ok_body(), "stop_reason", "refusal"))
    end)

    assert {:error, %Error{reason: :refused}} = Anthropic.complete(request(), opts())
  end

  test "no key makes no request" do
    Req.Test.stub(Anthropic, fn _ -> flunk("a request was made") end)
    assert {:error, %Error{reason: :disabled}} = Anthropic.complete(request(), opts(api_key: nil))
  end
end
