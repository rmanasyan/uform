defmodule Uform.Coach.TextTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Uform.Coach.Text

  # Words, spaces, sentence ends and backticks, mixed with multi-byte text:
  # accents, a combining mark, typographic quotes, an em dash, CJK and emoji.
  defp text do
    [
      StreamData.member_of([
        " ",
        ".",
        "!",
        "?",
        "`",
        "é",
        "ü",
        "ß",
        "e\u0301",
        "—",
        "“",
        "”",
        "日本",
        "🙂",
        "👩‍💻"
      ]),
      StreamData.string(:alphanumeric, min_length: 1, max_length: 12),
      StreamData.string(:printable, max_length: 6)
    ]
    |> StreamData.one_of()
    |> StreamData.list_of(max_length: 60)
    |> StreamData.map(&Enum.join/1)
  end

  property "a clamp is never longer than max, counted in graphemes" do
    check all(string <- text(), max <- StreamData.integer(2..120), max_runs: 500) do
      clamped = Text.clamp(string, max)
      assert String.length(clamped) <= max
      assert length(String.graphemes(clamped)) <= max
    end
  end

  test "short text is unchanged" do
    assert Text.clamp("Build a counter.", 280) == "Build a counter."
    assert Text.clamp(String.duplicate("a", 40), 40) == String.duplicate("a", 40)
  end

  test "a cut lands on the last sentence end and says it cut" do
    text = "First do this thing now. Then do the other thing after it. And a third that runs on"
    clamped = Text.clamp(text, 60)

    assert clamped == "First do this thing now. Then do the other thing after it."
    assert String.length(clamped) <= 60
  end

  test "without a usable sentence end it cuts at a word boundary" do
    text = "scale the Deployment to three replicas and watch the rollout finish cleanly"
    clamped = Text.clamp(text, 40)

    assert clamped == "scale the Deployment to three replicas…"
    assert String.length(clamped) <= 40
  end

  test "an early sentence end is skipped for a fuller cut at a word" do
    text = "Do it. then scale the Deployment to three replicas and watch the rollout"
    assert Text.clamp(text, 50) == "Do it. then scale the Deployment to three…"
  end

  test "text with no spaces is cut hard to the limit" do
    clamped = Text.clamp(String.duplicate("a", 300), 280)
    assert String.length(clamped) == 280
    assert String.ends_with?(clamped, "…")
  end

  test "never ends mid-word" do
    clamped =
      Text.clamp("Run mix new calc, then add a function and test it with ExUnit today", 36)

    assert clamped == "Run mix new calc, then add a…"
  end

  test "multi-byte text before the last sentence end is counted in characters" do
    text = "héllo wörld, und mehr. Zweiter Satz über Größe und Maß ist länger als das Limit"
    assert Text.clamp(text, 40) == "héllo wörld, und mehr."

    # the fixed bug: byte offsets from the scan used as character counts
    old = "héllo wörld. Zweiter Satz über Größe und Maß ist länger als das Limit hier"
    assert Text.clamp(old, 40) == "héllo wörld. Zweiter Satz über Größe…"
    assert String.length(Text.clamp(text, 40)) <= 40
  end

  test "typographic quotes and an em dash count once" do
    text = "“Run it” — then check the output. Next “scale it” — and watch the rollout finish"
    clamped = Text.clamp(text, 50)

    assert clamped == "“Run it” — then check the output."
    assert String.length(clamped) <= 50

    word = Text.clamp("“Run it” — then check the output carefully and scale it up now", 40)
    assert word == "“Run it” — then check the output…"
  end

  test "a max of 1 or less is a plain slice" do
    assert Text.clamp("abc", 1) == "a"
    assert Text.clamp("abc", 0) == ""
    assert Text.clamp("a", 1) == "a"
  end

  test "a sentence cut ends as the sentence does, with no ellipsis" do
    text = "Expose it with a Service. Then check that the Ingress can reach the pods behind it"
    assert Text.clamp(text, 50) == "Expose it with a Service."
    refute String.ends_with?(Text.clamp(text, 50), "…")
  end

  test "a cut never leaves an unpaired backtick" do
    text = "Run `kubectl apply -f deployment.yaml` and then watch the rollout complete"
    clamped = Text.clamp(text, 30)

    assert clamped == "Run…"
    assert length(String.split(clamped, "`")) |> rem(2) == 1

    whole = Text.clamp(text, 45)
    assert whole == "Run `kubectl apply -f deployment.yaml` and…"
  end
end
