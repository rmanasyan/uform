defmodule UformWeb.ReadinessCheckTest do
  use ExUnit.Case, async: true

  alias Uform.Coach.{Readiness, ReadinessGrade, Result}
  alias UformWeb.ReadinessCheck

  @questions %Readiness{
    questions:
      for(n <- 1..3, do: %Readiness.Question{prompt: "Question #{n}?", look_for: "Point #{n}."})
  }
  @asked %Result{status: :ai, value: @questions}
  @self_check %Result{status: :fallback, value: ["Try it."], reason: :timeout}
  @pass %Result{status: :ai, value: %ReadinessGrade{pass: true, feedback: []}}
  @not_yet %Result{status: :ai, value: %ReadinessGrade{pass: false, feedback: ["More."]}}
  @no_grade %Result{status: :fallback, value: nil, reason: :overloaded}
  @answers ["On the server.", "", "Streams."]

  defp answering do
    {:ok, check, _focus} = ReadinessCheck.questions_arrived(ReadinessCheck.new("s1"), @asked)
    check
  end

  defp grading do
    {:ok, check, _answers} = ReadinessCheck.submit(answering(), @answers)
    check
  end

  defp graded(result) do
    {:ok, check, _focus} = ReadinessCheck.grade_arrived(grading(), result)
    check
  end

  defp self_checking do
    {:ok, check, _focus} = ReadinessCheck.questions_arrived(ReadinessCheck.new("s1"), @self_check)
    check
  end

  test "new/1 opens asking on the step, with a blank draft per question" do
    check = ReadinessCheck.new("s1")

    assert %ReadinessCheck{step_id: "s1", phase: :asking, open?: true, retrying: false} = check
    assert check.drafts == List.duplicate("", Readiness.count())
    assert ReadinessCheck.focus(check) == %{to: "#readiness-loading"}
  end

  describe "questions_arrived/2" do
    test "an answer moves to answering, focused at the end of the first answer" do
      assert {:ok, check, focus} =
               ReadinessCheck.questions_arrived(ReadinessCheck.new("s1"), @asked)

      assert %ReadinessCheck{phase: :answering, questions: @questions, result: @asked} = check
      assert focus == %{to: "#answer-1", end: true}
    end

    test "a fallback moves to the self-check, focused on it" do
      assert {:ok, check, focus} =
               ReadinessCheck.questions_arrived(ReadinessCheck.new("s1"), @self_check)

      assert %ReadinessCheck{phase: :self_check, self_check: ["Try it."]} = check
      assert focus == %{to: "#readiness-fallback"}
    end

    test "is stale outside asking and a running retry" do
      assert ReadinessCheck.questions_arrived(answering(), @asked) == :stale
      assert ReadinessCheck.questions_arrived(self_checking(), @asked) == :stale
    end

    test "a retry that fails again keeps focus on Ask again; one that works moves it" do
      {:questions, retrying} = ReadinessCheck.retry(self_checking())

      assert {:ok, %ReadinessCheck{phase: :self_check, retrying: false}, nil} =
               ReadinessCheck.questions_arrived(retrying, @self_check)

      assert {:ok, %ReadinessCheck{phase: :answering, retrying: false}, %{to: "#answer-1"}} =
               ReadinessCheck.questions_arrived(retrying, @asked)
    end

    test "while hidden, questions wait unfocused and a fallback ends the check" do
      hidden = ReadinessCheck.hide(ReadinessCheck.new("s1"))

      assert {:ok, %ReadinessCheck{phase: :answering, open?: false}, nil} =
               ReadinessCheck.questions_arrived(hidden, @asked)

      assert {:ok, nil, nil} = ReadinessCheck.questions_arrived(hidden, @self_check)
    end
  end

  describe "submit/2" do
    test "good answers move to grading, trimmed, focused on the busy button" do
      assert {:ok, check, ["On the server.", "", "Streams."]} =
               ReadinessCheck.submit(answering(), [" On the server. ", "", "Streams."])

      assert %ReadinessCheck{phase: :grading, error: nil} = check
      assert check.drafts == [" On the server. ", "", "Streams."]
      assert ReadinessCheck.focus(check) == %{to: "#submit-answers"}
    end

    test "no answer at all flags the first field" do
      assert {:error, check} = ReadinessCheck.submit(answering(), ["", " ", ""])
      assert check.phase == :answering
      assert check.error == %{kind: :blank, field: 1, message: "Answer at least one question."}
    end

    test "a long answer flags its own field, counting in thousands" do
      long = String.duplicate("a", 1_081)
      assert {:error, check} = ReadinessCheck.submit(answering(), ["ok", long, "ok"])

      assert check.error == %{
               kind: :long,
               field: 2,
               message: "Answer 2 is 1,081 characters; keep it to 1,000 or fewer."
             }
    end
  end

  describe "edit/2" do
    test "keeps the drafts and clears a flag once the answer is fixed" do
      {:error, blank} = ReadinessCheck.submit(answering(), ["", "", ""])

      assert ReadinessCheck.edit(blank, [" ", "", ""]).error == blank.error

      assert %ReadinessCheck{error: nil, drafts: ["x", "", ""]} =
               ReadinessCheck.edit(blank, ["x", "", ""])

      {:error, long} = ReadinessCheck.submit(answering(), [String.duplicate("a", 1_001), "", ""])

      assert ReadinessCheck.edit(long, [String.duplicate("a", 1_001), "b", ""]).error ==
               long.error

      assert ReadinessCheck.edit(long, ["short", "", ""]).error == nil
    end
  end

  describe "grade_arrived/2" do
    test "a pass focuses Mark done; a fail Keep studying; a fallback its list" do
      assert {:ok, %ReadinessCheck{phase: :graded, grade: @pass}, %{to: "#readiness-mark-done"}} =
               ReadinessCheck.grade_arrived(grading(), @pass)

      assert {:ok, _check, %{to: "#readiness-keep-studying"}} =
               ReadinessCheck.grade_arrived(grading(), @not_yet)

      assert {:ok, _check, %{to: "#readiness-fallback"}} =
               ReadinessCheck.grade_arrived(grading(), @no_grade)
    end

    test "is stale outside grading and a running retry" do
      assert ReadinessCheck.grade_arrived(answering(), @pass) == :stale
      assert ReadinessCheck.grade_arrived(graded(@no_grade), @pass) == :stale
    end

    test "a retry that fails again keeps focus on Ask again" do
      {:grade, retrying, ["On the server.", "", "Streams."]} =
        ReadinessCheck.retry(graded(@no_grade))

      assert {:ok, %ReadinessCheck{retrying: false, grade: @no_grade}, nil} =
               ReadinessCheck.grade_arrived(retrying, @no_grade)

      assert {:ok, %ReadinessCheck{grade: @pass}, %{to: "#readiness-mark-done"}} =
               ReadinessCheck.grade_arrived(retrying, @pass)
    end

    test "a failed grade landing while hidden goes back to the answers" do
      hidden = ReadinessCheck.hide(grading())

      assert {:ok, %ReadinessCheck{phase: :answering, open?: false, answers: nil}, nil} =
               ReadinessCheck.grade_arrived(hidden, @no_grade)
    end
  end

  describe "hide/1 and reopen/1" do
    test "failed questions end the check; a failed grade keeps the answers form" do
      assert ReadinessCheck.hide(self_checking()) == nil

      assert %ReadinessCheck{phase: :answering, open?: false, grade: nil, answers: nil} =
               ReadinessCheck.hide(graded(@no_grade))
    end

    test "anything else is kept as it is, and reopens as it was" do
      check = graded(@pass)
      hidden = ReadinessCheck.hide(check)

      assert hidden == %{check | open?: false}
      assert ReadinessCheck.focus(hidden) == nil
      assert ReadinessCheck.reopen(hidden) == check
    end
  end

  test "retry/1 retries only a fallback, once" do
    assert {:questions, %ReadinessCheck{retrying: true}} = ReadinessCheck.retry(self_checking())
    assert ReadinessCheck.retry(graded(@pass)) == :ignore
    assert ReadinessCheck.retry(answering()) == :ignore

    {:questions, retrying} = ReadinessCheck.retry(self_checking())
    assert ReadinessCheck.retry(retrying) == :ignore
  end

  test "focus/1 is nil without a check" do
    assert ReadinessCheck.focus(nil) == nil
  end
end
