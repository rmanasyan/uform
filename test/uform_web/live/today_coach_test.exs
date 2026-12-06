defmodule UformWeb.TodayCoachTest do
  @moduledoc """
  The coach's transfer notes on Today (C5): the current step's notes, where
  they came from, and what happens when the model fails or answers late.
  """
  use UformWeb.ConnCase, async: true

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths

  setup :register_and_log_in_user

  setup %{scope: scope} do
    today = Date.utc_today()
    path_fixture(scope, today)
    # stored session cards: these tests are about the notes' calls alone
    session_cards_fixture(scope)
    {:ok, %{next_step: next, path: path}} = Paths.progress(scope, today)
    other = Enum.find(path.steps, &(&1.status == :pending and &1.id != next.id))
    %{today: today, next: next, other: other}
  end

  defp calls(kind) do
    receive do
      {:llm_call, ^kind, _pid} -> 1 + calls(kind)
    after
      0 -> 0
    end
  end

  # Answers "A" the first time and blocks until released, then answers fast.
  defp block_first_call(test_pid) do
    counter = start_supervised!({Agent, fn -> 0 end})

    script_llm(test_pid, %{
      transfer_notes: fn _request ->
        if Agent.get_and_update(counter, &{&1, &1 + 1}) == 0 do
          receive do
            :go -> {:ok, notes_response(%{"differs" => ["Answer for the first step."]})}
          end
        else
          {:ok, response(:transfer_notes)}
        end
      end
    })
  end

  test "shows AI notes for the current step", %{conn: conn, next: next} do
    script_llm(self(), %{
      transfer_notes: fn _request ->
        receive do
          :go -> {:ok, response(:transfer_notes)}
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")
    assert_receive {:llm_call, :transfer_notes, pid}

    assert has_element?(view, "#coach-notes[data-step-id='#{next.id}'] [data-status=loading]")
    # nothing to ask again about until a first answer lands
    refute has_element?(view, "#coach-notes-refresh")
    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#session #coach-notes[data-step-id='#{next.id}']")
    assert has_element?(view, "#coach-notes-badge[data-status=ai]")
    assert has_element?(view, "#coach-notes-adjust", "This step could take about")
    assert has_element?(view, "#coach-notes-adjust", "less (20%)")

    # as reference beside the session card: the rest waits behind a
    # disclosure, and the card's task stands in for the micro-task
    assert has_element?(view, "#coach-notes-more-toggle[aria-expanded=false]", "Reference")
    assert has_element?(view, "#coach-notes-more", "React.js")
    assert has_element?(view, "#coach-notes-more", "State lives on the server")
    refute has_element?(view, "#coach-notes-task")
    refute has_element?(view, "#coach-notes", "Build a counter LiveView")
    assert has_element?(view, "#coach-notes-more [href]")

    assert has_element?(
             view,
             ~s|#coach-notes a[href="https://hexdocs.pm/phoenix_live_view"][target=_blank][rel="noopener noreferrer"]|
           )
  end

  test "cached notes show without a call", %{conn: conn, scope: scope, next: next} do
    script_llm(self())
    {:ok, _} = Paths.put_step_coach(scope, next.id, cached_coach())

    {:ok, view, _html} = live(conn, ~p"/today")
    render_async(view)

    assert has_element?(view, "#coach-notes-badge[data-status=cached]")
    refute has_element?(view, "#coach-notes-badge", "(")
    refute_received {:llm_call, :transfer_notes, _}
  end

  test "a failed call with nothing to add beside the card shows no notes, and the step still works",
       %{conn: conn, next: next} do
    script_llm(self(), %{
      transfer_notes: fn _ ->
        receive do
          :go -> error(:overloaded)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")
    assert_receive {:llm_call, :transfer_notes, pid}
    assert has_element?(view, "#coach-notes [data-status=loading]")

    send(pid, :go)
    render_async(view)

    # the step's standard notes keep the estimate, and their micro-task gives
    # way to the session card's task: nothing is left to show
    refute has_element?(view, "#coach-notes")
    assert has_element?(view, "#session-card-task")

    view |> element("#mark-done") |> render_click()
    assert has_element?(view, "#notice", "Marked #{next.name} done")
    # the next step's notes are asked for; let that finish inside the test
    assert_receive {:llm_call, :transfer_notes, pid}
    send(pid, :go)
    render_async(view)
  end

  test "a cut-off answer over saved notes keeps them and says why", %{
    conn: conn,
    scope: scope,
    next: next
  } do
    reference_notes_fixture(scope, next.id)
    script_llm(self(), %{transfer_notes: fn _ -> error(:max_tokens) end})
    {:ok, view, _html} = live(conn, ~p"/today")

    view |> element("#coach-notes-refresh") |> render_click()
    render_async(view)

    assert has_element?(view, "#coach-notes-badge[data-status=cached]", "AI answer was cut off")
    assert has_element?(view, "#coach-notes-more", "State lives on the server.")
  end

  test "ask again keeps the saved answer when the call fails", %{conn: conn} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    render_async(view)
    assert has_element?(view, "#coach-notes-badge[data-status=ai]")

    script_llm(self(), %{transfer_notes: fn _ -> error(:timeout) end})
    html = view |> element("#coach-notes-refresh") |> render_click()
    # the click's own render, before the failed answer can land: the button
    # shows it is busy (and isn't disabled, so focus stays), the saved
    # notes stay on the page
    document = LazyHTML.from_fragment(html)
    assert document |> LazyHTML.query("#coach-notes-refresh[aria-busy=true]") |> Enum.count() == 1
    assert document |> LazyHTML.query("#coach-notes-refresh[disabled]") |> Enum.count() == 0

    assert document
           |> LazyHTML.query("#coach-notes[aria-busy=true] #coach-notes-adjust")
           |> Enum.count() == 1

    render_async(view)
    assert has_element?(view, "#coach-notes-refresh[aria-busy=false]")

    assert has_element?(view, "#coach-notes-badge[data-status=cached]", "AI took too long")
    assert has_element?(view, "#coach-notes", "State lives on the server")
  end

  test "a late answer for a finished step doesn't show on the next one", %{
    conn: conn,
    scope: scope,
    next: first,
    today: today
  } do
    block_first_call(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    assert_receive {:llm_call, :transfer_notes, pid}

    view |> element("#mark-done") |> render_click()
    {:ok, %{next_step: second}} = Paths.progress(scope, today)
    refute second.id == first.id

    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#coach-notes[data-step-id='#{second.id}'] [data-status=ai]")
    refute has_element?(view, "#coach-notes", "Answer for the first step.")
    assert has_element?(view, "#coach-notes", "State lives on the server")

    assert {:ok, %{coach: %{"notes" => %{"differs" => ["Answer for the first step."]}}}} =
             Paths.get_step(scope, first.id)
  end

  test "two presses of ask again make one call", %{conn: conn, next: next} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    render_async(view)
    assert calls(:transfer_notes) == 1

    block_first_call(self())
    view |> element("#coach-notes-refresh") |> render_click()
    assert_receive {:llm_call, :transfer_notes, pid}

    # the second press (a stale button, or a double click) is ignored
    render_click(view, "refresh_notes", %{"id" => next.id})
    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#coach-notes", "Answer for the first step.")
    assert calls(:transfer_notes) == 0
  end

  test "ask again for a step that isn't the current one does nothing", %{
    conn: conn,
    other: other
  } do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    render_async(view)
    assert calls(:transfer_notes) == 1

    # a real step of the path, but not the one on Today, and a missing id
    render_click(view, "refresh_notes", %{"id" => other.id})
    render_click(view, "refresh_notes", %{})
    render_async(view)

    refute_received {:llm_call, :transfer_notes, _}
  end

  test "a reload during the call doesn't start a second one", %{
    conn: conn,
    scope: scope,
    today: today
  } do
    block_first_call(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    assert_receive {:llm_call, :transfer_notes, pid}

    # a PubSub reload while the call runs (logging time broadcasts the path)
    {:ok, %{next_step: step}} = Paths.progress(scope, today)
    {:ok, _} = Paths.log_session(scope, step.id, 5, today)
    _ = render(view)

    assert has_element?(view, "#coach-notes [data-status=loading]")
    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#coach-notes [data-status=ai]")
    assert calls(:transfer_notes) == 0
  end

  test "AI text is shown as text, and links off the allow-list are dropped", %{
    conn: conn,
    scope: scope,
    next: next
  } do
    script_llm(self())

    coach =
      cached_coach(%{
        "differs" => ["<b>x</b> then run `mix new calc` and `<i>z</i>`"],
        "doc_links" => [
          %{"title" => "Fine", "url" => "https://hexdocs.pm/ecto"},
          %{"title" => "Script", "url" => "javascript:alert(1)"},
          %{"title" => "Plain", "url" => "http://hexdocs.pm/ecto"},
          %{"title" => "Elsewhere", "url" => "https://evil.example/x"}
        ]
      })

    {:ok, _} = Paths.put_step_coach(scope, next.id, coach)
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#coach-notes", "<b>x</b>")
    refute has_element?(view, "#coach-notes b")
    refute has_element?(view, "#coach-notes i")
    # backtick spans are code, their text still escaped
    assert has_element?(view, "#coach-notes-differs code", "mix new calc")
    assert has_element?(view, "#coach-notes-differs code", "<i>z</i>")
    assert has_element?(view, ~s|#coach-notes a[href="https://hexdocs.pm/ecto"]|)
    refute has_element?(view, "#coach-notes a[href^=javascript]")
    refute has_element?(view, "#coach-notes a[href^='http:']")
    refute has_element?(view, "#coach-notes a[href*=evil]")
  end

  test "a crashed notes task falls back to the standard notes", %{conn: conn} do
    script_llm(self(), %{transfer_notes: fn _ -> raise "boom" end})

    capture_log(fn ->
      {:ok, view, _html} = live(conn, ~p"/today")
      render_async(view)

      # the standard notes add nothing beside the card, so the loading zone
      # gives way to none, and the step still works
      refute has_element?(view, "#coach-notes")
      assert has_element?(view, "#mark-done")
    end)
  end

  defp cached_coach(changes \\ %{}) do
    notes =
      %{
        "carries_over" => [
          %{"from" => "reactjs", "note" => "Components map to function components."}
        ],
        "differs" => ["State lives on the server."],
        "pitfalls" => ["Large lists in assigns."],
        "adjust" => %{"action" => "keep", "pct" => 0, "reason" => "Fine."},
        "micro_task" => "Build a counter.",
        "doc_links" => []
      }
      |> Map.merge(changes)

    %{"notes" => notes, "model" => "claude-opus-5-5", "at" => "2026-12-06T09:00:00Z"}
  end
end
