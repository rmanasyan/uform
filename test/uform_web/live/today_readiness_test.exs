defmodule UformWeb.TodayReadinessTest do
  @moduledoc """
  The readiness check on Today (C5): three questions about the current step,
  the learner's written answers graded, and what to do when a call fails.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths

  setup :register_and_log_in_user

  setup %{scope: scope} do
    today = Date.utc_today()
    path_fixture(scope, today)
    # stored notes: opening Today (or moving on) asks the model for none
    coach_notes_fixture(scope)
    {:ok, %{next_step: next, path: path}} = Paths.progress(scope, today)
    pending = Enum.filter(path.steps, &(&1.status == :pending))
    %{next: next, other: Enum.at(pending, 1)}
  end

  @answers %{
    "answers" => %{"1" => "On the server.", "2" => "Over the websocket.", "3" => "Long lists."}
  }

  defp calls(kind) do
    receive do
      {:llm_call, ^kind, _pid} -> 1 + calls(kind)
    after
      0 -> 0
    end
  end

  defp open_check(conn) do
    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#check-me") |> render_click()
    render_async(view)
    view
  end

  defp submit_answers(view, answers \\ @answers) do
    view |> form("#readiness-form", answers) |> render_submit()
    render_async(view)
  end

  test "pass, then mark done", %{conn: conn, next: next, other: other} do
    script_llm(self())
    view = open_check(conn)

    assert has_element?(view, "#readiness-sheet")
    assert has_element?(view, "#readiness-sheet [data-status=ai]")
    assert has_element?(view, "#readiness-form #answer-1")
    assert has_element?(view, "#readiness-form #answer-2")
    assert has_element?(view, "#readiness-form #answer-3")
    assert has_element?(view, "#readiness-form", "Where does a LiveView keep its state")

    submit_answers(view)

    assert has_element?(view, "#readiness-result", "You're ready for the next step.")
    assert has_element?(view, "#readiness-mark-done")
    refute has_element?(view, "#readiness-keep-studying")

    view |> element("#readiness-mark-done") |> render_click()

    refute has_element?(view, "#readiness-sheet")
    assert has_element?(view, "#notice", "Marked #{next.name} done")
    assert has_element?(view, "#steps-done", "1 of ")
    assert has_element?(view, "#session", other.name)
    assert calls(:readiness_questions) == 1
    assert calls(:readiness_grade) == 1
  end

  test "a failing grade shows the feedback, and Keep studying closes", %{conn: conn} do
    fail =
      Jason.encode!(%{
        "pass" => false,
        "feedback" => ["Streams are worth another look before you move on."]
      })

    script_llm(self(), %{
      readiness_grade: fn _request ->
        {:ok, %{response(:readiness_grade) | json: Jason.decode!(fail)}}
      end
    })

    view = open_check(conn)
    submit_answers(view)

    assert has_element?(view, "#readiness-result", "Streams are worth another look")
    refute has_element?(view, "#readiness-result", "You're ready")
    assert has_element?(view, "#readiness-mark-done")

    view |> element("#readiness-keep-studying") |> render_click()
    refute has_element?(view, "#readiness-sheet")
  end

  test "questions fail: self-check, then mark done", %{conn: conn, next: next} do
    script_llm(self(), %{readiness_questions: fn _ -> error(:overloaded) end})
    view = open_check(conn)

    assert has_element?(view, "#readiness-sheet [data-status=fallback]", "Self-check")
    assert has_element?(view, "#readiness-sheet [data-status=fallback]", "AI is overloaded")
    assert has_element?(view, "#readiness-self-check li", "in your own words")
    assert has_element?(view, "#readiness-self-check li", "official docs")
    assert has_element?(view, "#readiness-self-check li", "differs from")
    refute has_element?(view, "#readiness-self-check input")
    refute has_element?(view, "#readiness-form")

    view |> element("#readiness-mark-done") |> render_click()
    assert has_element?(view, "#notice", "Marked #{next.name} done")
    assert has_element?(view, "#steps-done", "1 of ")
    refute has_element?(view, "#readiness-sheet")
  end

  test "grading fails: answers beside what to look for", %{conn: conn} do
    script_llm(self(), %{readiness_grade: fn _ -> error(:timeout) end})
    view = open_check(conn)
    submit_answers(view)

    assert has_element?(view, "#readiness-result [data-status=fallback]", "Self-check")
    assert has_element?(view, "#readiness-result [data-status=fallback]", "AI took too long")
    assert has_element?(view, "#readiness-result", "On the server.")
    assert has_element?(view, "#readiness-result", "State lives in the server process")
    assert has_element?(view, "#readiness-mark-done")
  end

  test "mark done acts on the quiz's step", %{conn: conn, scope: scope, next: next, other: other} do
    script_llm(self())
    view = open_check(conn)

    render_click(view, "readiness_done", %{"id" => other.id})

    assert has_element?(view, "#notice", "Marked #{next.name} done")
    assert {:ok, %{status: :done}} = Paths.get_step(scope, next.id)
    assert {:ok, %{status: :pending}} = Paths.get_step(scope, other.id)
  end

  test "bad answers show one message per cause on the field, and ask nothing", %{conn: conn} do
    script_llm(self())
    view = open_check(conn)

    view
    |> form("#readiness-form", %{"answers" => %{"1" => " ", "2" => "", "3" => "  "}})
    |> render_submit()

    assert has_element?(view, "#answer-1-error-0", "Answer at least one question.")
    assert has_element?(view, "#answer-1[aria-invalid=true][aria-describedby=answer-1-error-0]")
    assert_push_event(view, "focus", %{to: "#answer-1"})
    assert calls(:readiness_grade) == 0

    too_long = String.duplicate("x", 1081)

    view
    |> form("#readiness-form", %{"answers" => %{"1" => "a", "2" => too_long, "3" => "c"}})
    |> render_submit()

    assert has_element?(
             view,
             "#answer-2-error-0",
             "Answer 2 is 1,081 characters; keep it to 1,000 or fewer."
           )

    assert has_element?(view, "#answer-2[aria-invalid=true]")
    refute has_element?(view, "#answer-1[aria-invalid]")
    assert has_element?(view, "#readiness-sheet", "up to 1,000 characters")
    assert calls(:readiness_grade) == 0

    # exactly 1000 is allowed
    exact = String.duplicate("x", 1000)

    view
    |> form("#readiness-form", %{"answers" => %{"1" => exact, "2" => "b", "3" => "c"}})
    |> render_submit()

    render_async(view)
    assert has_element?(view, "#readiness-result")
    assert calls(:readiness_grade) == 1
  end

  test "while questions load the sheet shows a skeleton, and a second press asks nothing", %{
    conn: conn
  } do
    script_llm(self(), %{
      readiness_questions: fn _ ->
        receive do
          :go -> {:ok, response(:readiness_questions)}
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#check-me") |> render_click()
    assert_receive {:llm_call, :readiness_questions, pid}

    assert has_element?(view, "#readiness-sheet [data-status=loading]")
    assert has_element?(view, "#readiness-sheet .skeleton")

    # the loading region takes focus, so Tab can't reach the page behind
    assert has_element?(view, "#readiness-loading[tabindex='-1']")
    assert_push_event(view, "focus", %{to: "#readiness-loading"})

    # a second press starts nothing
    render_click(view, "check_me", %{})

    send(pid, :go)
    render_async(view)
    refute_received {:llm_call, :readiness_questions, _}
    refute has_element?(view, "#readiness-sheet .skeleton")
    assert has_element?(view, "#readiness-form")
  end

  test "an answer that lands while the sheet is closed waits for the reopen", %{conn: conn} do
    script_llm(self(), %{
      readiness_questions: fn _ ->
        receive do
          :go -> {:ok, response(:readiness_questions)}
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#check-me") |> render_click()
    assert_receive {:llm_call, :readiness_questions, pid}

    render_click(view, "close_readiness", %{})
    send(pid, :go)
    render_async(view)
    refute has_element?(view, "#readiness-sheet")

    view |> element("#check-me") |> render_click()
    assert has_element?(view, "#readiness-form")
    refute_received {:llm_call, :readiness_questions, _}
  end

  test "closing keeps the questions and the typed answers, and reopening asks nothing", %{
    conn: conn
  } do
    script_llm(self())
    view = open_check(conn)
    assert calls(:readiness_questions) == 1

    view |> form("#readiness-form", @answers) |> render_change()
    render_click(view, "close_readiness", %{})
    refute has_element?(view, "#readiness-sheet")

    view |> element("#check-me") |> render_click()
    assert has_element?(view, "#readiness-form", "Where does a LiveView keep its state")
    assert has_element?(view, "#answer-1", "On the server.")
    assert has_element?(view, "#answer-3", "Long lists.")
    assert calls(:readiness_questions) == 0

    # finishing the check (Keep studying) ends it: the next press asks again
    submit_answers(view)
    render_click(view, "finish_readiness", %{})
    view |> element("#check-me") |> render_click()
    render_async(view)
    assert calls(:readiness_questions) == 1
  end

  test "grading keeps the answers on screen, read-only, with a busy button, and one press asks once",
       %{conn: conn} do
    script_llm(self(), %{
      readiness_grade: fn _ ->
        receive do
          :go -> {:ok, response(:readiness_grade)}
        end
      end
    })

    view = open_check(conn)
    view |> form("#readiness-form", @answers) |> render_submit()
    assert_receive {:llm_call, :readiness_grade, pid}

    assert has_element?(view, "#answer-1[readonly]", "On the server.")
    assert has_element?(view, "#submit-answers[aria-busy=true][data-busy-server]")

    # submitting again while it grades makes no second call
    render_submit(view, "submit_answers", @answers)
    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#readiness-result")
    assert_push_event(view, "focus", %{to: "#readiness-mark-done"})
    refute_received {:llm_call, :readiness_grade, _}
  end

  test "completing the step elsewhere closes the check", %{conn: conn, scope: scope, next: next} do
    script_llm(self())
    view = open_check(conn)
    assert has_element?(view, "#readiness-sheet")

    {:ok, _} = Paths.complete_step(scope, next.id)
    # the broadcast reloads Today
    _ = render(view)

    refute has_element?(view, "#readiness-sheet")
    refute has_element?(view, "#readiness-mark-done")
  end

  test "events without a check open do nothing", %{conn: conn} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    render_click(view, "readiness_done", %{})
    render_click(view, "close_readiness", %{})
    render_click(view, "finish_readiness", %{})
    render_submit(view, "submit_answers", @answers)

    refute has_element?(view, "#notice")
    refute has_element?(view, "#readiness-sheet")
    assert calls(:readiness_grade) == 0
  end

  describe "a failed check can be retried" do
    test "closing after failed questions, the next press asks again", %{conn: conn} do
      script_llm(self(), %{readiness_questions: fn _ -> error(:timeout) end})
      view = open_check(conn)
      assert has_element?(view, "[data-status=fallback]", "AI took too long")
      assert calls(:readiness_questions) == 1

      # not Mark done: Enter on a fresh sheet must not complete the step
      assert_push_event(view, "focus", %{to: "#readiness-fallback"})

      render_click(view, "close_readiness", %{})
      script_llm(self())
      view |> element("#check-me") |> render_click()
      render_async(view)

      assert has_element?(view, "#readiness-form")
      assert calls(:readiness_questions) == 1
    end

    test "Ask again on the self-check asks the questions once", %{conn: conn} do
      script_llm(self(), %{readiness_questions: fn _ -> error(:overloaded) end})
      view = open_check(conn)
      assert has_element?(view, "#readiness-retry[aria-label]", "Ask again")
      assert calls(:readiness_questions) == 1

      script_llm(self())
      view |> element("#readiness-retry") |> render_click()
      render_click(view, "retry_readiness", %{})
      render_async(view)

      assert has_element?(view, "#readiness-form")
      assert calls(:readiness_questions) == 1
    end

    test "Ask again on a failed grade grades the same answers once", %{conn: conn} do
      script_llm(self(), %{readiness_grade: fn _ -> error(:timeout) end})
      view = open_check(conn)
      submit_answers(view)
      assert has_element?(view, "#readiness-compare")
      assert calls(:readiness_questions) == 1
      assert calls(:readiness_grade) == 1
      assert_push_event(view, "focus", %{to: "#readiness-fallback"})

      test_pid = self()

      script_llm(test_pid, %{
        readiness_grade: fn request ->
          assert request.prompt =~ "On the server."
          {:ok, response(:readiness_grade)}
        end
      })

      view |> element("#readiness-retry") |> render_click()
      render_click(view, "retry_readiness", %{})
      render_async(view)

      assert has_element?(view, "#readiness-result", "You're ready for the next step.")
      assert_push_event(view, "focus", %{to: "#readiness-mark-done"})
      assert calls(:readiness_grade) == 1
      assert calls(:readiness_questions) == 0
    end

    test "closing after a failed grade keeps the answers; resubmitting asks again", %{conn: conn} do
      script_llm(self(), %{readiness_grade: fn _ -> error(:timeout) end})
      view = open_check(conn)
      submit_answers(view)
      assert calls(:readiness_questions) == 1
      assert calls(:readiness_grade) == 1

      render_click(view, "close_readiness", %{})
      script_llm(self())
      view |> element("#check-me") |> render_click()

      assert has_element?(view, "#answer-2", "Over the websocket.")
      assert calls(:readiness_questions) == 0

      view |> form("#readiness-form") |> render_submit()
      render_async(view)
      assert has_element?(view, "#readiness-result", "You're ready")
    end
  end

  test "the grading fallback lists the answers numbered, with no leading newline", %{conn: conn} do
    script_llm(self(), %{readiness_grade: fn _ -> error(:timeout) end})
    view = open_check(conn)
    submit_answers(view)

    assert has_element?(view, "#readiness-compare.list-decimal")
    html = view |> element("#compare-1-answer") |> render()
    assert html =~ ~r/>On the server\.<\/p>$/
  end

  test "reopening while answering puts the caret at the end of the draft", %{conn: conn} do
    script_llm(self())
    view = open_check(conn)
    assert_push_event(view, "focus", %{to: "#answer-1", end: true})
  end

  test "a corrected answer stops being flagged", %{conn: conn} do
    script_llm(self())
    view = open_check(conn)

    view
    |> form("#readiness-form", %{"answers" => %{"1" => "", "2" => "", "3" => ""}})
    |> render_submit()

    assert has_element?(view, "#answer-1[aria-invalid=true]")

    view |> form("#readiness-form", @answers) |> render_change()
    refute has_element?(view, "[aria-invalid]")
    refute has_element?(view, "#answer-1-error-0")
  end

  describe "Ask again keeps the fallback on screen" do
    test "the self-check stays, with Ask again busy, until the retry answers", %{conn: conn} do
      script_llm(self(), %{readiness_questions: fn _ -> error(:timeout) end})
      view = open_check(conn)
      assert calls(:readiness_questions) == 1

      script_llm(self(), %{
        readiness_questions: fn _ ->
          receive do
            :go -> error(:overloaded)
          end
        end
      })

      view |> element("#readiness-retry") |> render_click()
      assert_receive {:llm_call, :readiness_questions, pid}

      assert has_element?(view, "#readiness-fallback #readiness-self-check")
      assert has_element?(view, "#readiness-retry[aria-busy=true][data-busy-server]")
      refute has_element?(view, "#readiness-loading")

      # a second press while it runs asks nothing
      render_click(view, "retry_readiness", %{})
      send(pid, :go)
      render_async(view)

      assert has_element?(view, "#readiness-badge", "AI is overloaded")
      assert has_element?(view, "#readiness-retry[aria-busy=false]")
      refute_received {:llm_call, :readiness_questions, _}
    end

    test "a failed grade stays on screen while it retries", %{conn: conn} do
      script_llm(self(), %{readiness_grade: fn _ -> error(:timeout) end})
      view = open_check(conn)
      submit_answers(view)
      assert calls(:readiness_grade) == 1

      script_llm(self(), %{
        readiness_grade: fn _ ->
          receive do
            :go -> error(:overloaded)
          end
        end
      })

      view |> element("#readiness-retry") |> render_click()
      assert_receive {:llm_call, :readiness_grade, pid}
      assert has_element?(view, "#readiness-compare")
      assert has_element?(view, "#readiness-retry[aria-busy=true]")

      send(pid, :go)
      render_async(view)
      assert has_element?(view, "#readiness-badge", "AI is overloaded")
      assert has_element?(view, "#readiness-retry[aria-busy=false]")
    end
  end
end
