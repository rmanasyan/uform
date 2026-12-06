defmodule Uform.Paths.LearningPathTest do
  use ExUnit.Case, async: true

  alias Uform.Paths.LearningPath

  doctest LearningPath

  describe "level_changes/1" do
    test "pairs a skill that is both added and removed as a level change" do
      diff = %{
        "added" => [%{"key" => "docker", "to" => 2}, %{"key" => "ecto", "to" => 3}],
        "removed" => [%{"key" => "ecto", "to" => 2}, %{"key" => "sql", "to" => 1}],
        "moved" => [%{"key" => "otp", "to" => 2}]
      }

      assert LearningPath.level_changes(diff) == %{
               changed: [%{"key" => "ecto", "from" => 2, "to" => 3}],
               added: [%{"key" => "docker", "to" => 2}],
               removed: [%{"key" => "sql", "to" => 1}]
             }
    end

    test "a lowered target pairs the same way" do
      diff = %{
        "added" => [%{"key" => "ecto", "to" => 1}],
        "removed" => [%{"key" => "ecto", "to" => 3}]
      }

      assert %{changed: [%{"key" => "ecto", "from" => 3, "to" => 1}], added: [], removed: []} =
               LearningPath.level_changes(diff)
    end

    test "a diff without the groups has no changes" do
      assert LearningPath.level_changes(%{}) == %{changed: [], added: [], removed: []}
    end
  end
end
