defmodule Uform.LLM.FakeTest do
  use ExUnit.Case, async: true

  alias Uform.LLM.{Error, Fake, Request}

  @moduletag :tmp_dir

  defp request(kind) do
    %Request{kind: kind, system: "s", prompt: "p", schema: %{}, max_tokens: 10}
  end

  test "reads the kind's fixture through Response.from_api/1", %{tmp_dir: dir} do
    body = %{
      "model" => "fixture",
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => ~s({"ok":true})}],
      "usage" => %{"input_tokens" => 3, "output_tokens" => 4}
    }

    File.write!(Fake.fixture_path(:interpret_goal, dir), Jason.encode!(body))

    assert {:ok, %{json: %{"ok" => true}, model: "fixture", output_tokens: 4}} =
             Fake.complete(request(:interpret_goal), fixtures_dir: dir)
  end

  test "a missing fixture is unavailable", %{tmp_dir: dir} do
    assert {:error, %Error{reason: :unavailable}} =
             Fake.complete(request(:transfer_notes), fixtures_dir: dir)
  end

  test "complete/1 exists for Mox.stub_with" do
    Code.ensure_loaded!(Fake)
    assert function_exported?(Fake, :complete, 1)
  end
end
