defmodule Mix.Tasks.Uform.Llm.RecordTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Uform.Llm.Record

  # Only the argument checks run here: they fail before the app starts, so no
  # key is read and no call is made.
  test "--only refuses a kind with no sample, naming the ones there are" do
    error = assert_raise Mix.Error, fn -> Record.run(["--only", "nope"]) end
    assert error.message =~ ~s(Unknown kind "nope")
    assert error.message =~ "readiness_questions"
  end

  test "an unknown option is refused" do
    assert_raise Mix.Error, ~r/Unknown or malformed option/, fn -> Record.run(["--all"]) end
  end
end
