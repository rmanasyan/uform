defmodule Uform.Coach.SchemaTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.Schema

  test "an object is closed, requires every field, and keeps their order on the wire" do
    object =
      Schema.object([{"prompt", %{"type" => "string"}}, {"look_for", %{"type" => "string"}}])

    assert object["type"] == "object"
    assert object["additionalProperties"] == false
    assert object["required"] == ["prompt", "look_for"]
    assert object["properties"]["prompt"] == %{"type" => "string"}

    assert Jason.encode!(object["properties"]) ==
             ~s({"prompt":{"type":"string"},"look_for":{"type":"string"}})
  end
end
