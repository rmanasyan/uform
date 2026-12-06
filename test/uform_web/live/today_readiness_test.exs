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
    assert has_element?(view, "#readiness-self-check input[type=checkbox]")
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

  test "bad answers show an inline error and ask nothing", %{conn: conn} do
    script_llm(self())
    view = open_check(conn)

    html =
      view
      |> form("#readiness-form", %{"answers" => %{"1" => " ", "2" => "", "3" => "  "}})
      |> render_submit()

    assert html =~ "Answer at least one question"
    assert has_element?(view, "#readiness-form")
    assert calls(:readiness_grade) == 0

    too_long = String.duplicate("x", 1001)

    view
    |> form("#readiness-form", %{"answers" => %{"1" => too_long, "2" => "b", "3" => "c"}})
    |> render_submit()

    assert has_element?(view, "#readiness-error")
    assert calls(:readiness_grade) == 0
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

    # a second press, and the sheet's own state, start nothing
    render_click(view, "check_me", %{})
    refute_receive {:llm_call, :readiness_questions, _}, 50

    send(pid, :go)
    render_async(view)
    refute has_element?(view, "#readiness-sheet .skeleton")
    assert has_element?(view, "#readiness-form")
  end

  test "an answer that lands after the sheet closed shows nothing", %{conn: conn} do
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
  end

  test "events without a check open do nothing", %{conn: conn} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    render_click(view, "readiness_done", %{})
    render_click(view, "close_readiness", %{})
    render_submit(view, "submit_answers", @answers)

    refute has_element?(view, "#notice")
    refute has_element?(view, "#readiness-sheet")
    assert calls(:readiness_grade) == 0
  end
end
