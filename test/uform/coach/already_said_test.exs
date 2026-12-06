defmodule Uform.Coach.AlreadySaidTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.AlreadySaid
  alias Uform.Paths.PathStep

  defp step(position, attrs \\ []) do
    struct!(PathStep, Keyword.merge([position: position, coach: nil, transfer_note: nil], attrs))
  end

  defp notes(texts),
    do: %{"notes" => %{"carries_over" => Enum.map(texts, &%{"from" => "x", "note" => &1})}}

  defp syllabus(texts) do
    topics = for t <- texts, do: %{"carry" => %{"from" => "x", "note" => t}}
    %{"syllabus" => %{"topics" => topics}}
  end

  test "takes the step's transfer note and earlier steps' notes and syllabus carries, newest first, deduped, at most 12" do
    first = step(1, coach: notes(["first note", "shared"]))
    second = step(2, coach: Map.merge(notes(["second note"]), syllabus(["shared", "none?", ""])))
    skipped = step(nil, coach: notes(["skipped note"]))
    later = step(4, coach: notes(["later note"]))
    current = step(3, transfer_note: "  own note  ")

    assert AlreadySaid.lines([first, second, skipped, current, later], current) == [
             "own note",
             "second note",
             "shared",
             "none?",
             "first note"
           ]
  end

  test "keeps at most 12 lines, each clamped to 160" do
    many = step(1, coach: notes(for n <- 1..20, do: "note #{n}"))
    long = step(2, coach: notes([String.duplicate("word ", 60)]))
    current = step(3)

    lines = AlreadySaid.lines([many, long, current], current)

    assert length(lines) == 12
    assert Enum.all?(lines, &(String.length(&1) <= 160))
    assert hd(lines) =~ "word"
  end

  test "a step with no position has only its own note" do
    first = step(1, coach: notes(["first"]))
    skipped = step(nil, transfer_note: "mine")

    assert AlreadySaid.lines([first, skipped], skipped) == ["mine"]
  end
end
