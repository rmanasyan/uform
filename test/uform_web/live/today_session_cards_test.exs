defmodule UformWeb.TodaySessionCardsTest do
  @moduledoc """
  Today's session card (C5): one card per session of the current step, with
  its topic, a task and a quick check, the calls that fetch what's missing,
  and what shows when a call fails. The coach's notes move behind
  "Reference".

  The first step of `path_fixture/2` is API (108 minutes): 6 sessions of 20
  minutes. `session_cards_fixture/1` stores the standard phases for it,
  fitted to [1, 2, 1, 1, 1] sessions, and a card with a check for every
  session; the right answer is choice 1.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  import Ecto.Query, only: [from: 2]

  alias Uform.LLM.Fake
  alias Uform.{Paths, Profiles, Repo}
  alias Uform.Paths.PathStep
  alias UformWeb.CoachText

  setup :register_and_log_in_user

  setup %{scope: scope} do
    today = Date.utc_today()
    path_fixture(scope, today)
    {:ok, %{next_step: step, path: path}} = Paths.progress(scope, today)
    second = path.steps |> Enum.filter(&(&1.status == :pending)) |> Enum.at(1)
    %{today: today, step: step, second: second}
  end

  # The coach's calls chain (a topic list, then its cards), and each
  # render_async waits only for the calls already running.
  defp settle(view) do
    for _ <- 1..3, do: render_async(view, 2_000)
    :ok
  end

  defp calls(kind) do
    receive do
      {:llm_call, ^kind, _pid} -> 1 + calls(kind)
    after
      0 -> 0
    end
  end

  # Takes a step's stored topics and cards away, or one batch of its cards:
  # the keys go, as on a step that never had them.
  defp forget(scope, step), do: drop_coach(scope, step, &Map.drop(&1, ["syllabus", "cards"]))

  defp forget(scope, step, key),
    do: drop_coach(scope, step, &Map.update!(&1, "cards", fn cards -> Map.delete(cards, key) end))

  defp drop_coach(scope, step, fun) do
    {:ok, %{coach: coach}} = Paths.get_step(scope, step.id)

    {1, _} =
      Repo.update_all(from(s in PathStep, where: s.id == ^step.id), set: [coach: fun.(coach)])
  end

  # The card's line under its title: the session in its topic and the topic
  # in the step, each a reading, then the kind in words.
  defp session_line?(view, session, topic, words) do
    reading?(view, "#session-card-session", session) and
      reading?(view, "#session-card-session", topic) and
      has_element?(view, "#session-card-session", ", #{words}.")
  end

  # A reading inside `selector` that reads aloud exactly `text`.
  defp reading?(view, selector, text),
    do: has_element?(view, "#{selector} [data-reading] > .sr-only", ~r/^#{text}$/)

  defp stored_cards(scope, step) do
    {:ok, step} = Paths.get_step(scope, step.id)
    step.coach["cards"] || %{}
  end

  # A cards answer that can't make a quiz: each check has two choices.
  defp two_choice_cards do
    card = %{
      "idea" => "An idea.",
      "task" => "A task.",
      "doc_url" => "",
      "check" => %{
        "question" => "Which?",
        "choices" => ["Yes", "No"],
        "answer" => 0,
        "why" => "So."
      }
    }

    {:ok, %{response(:topic_cards) | json: %{"cards" => List.duplicate(card, 4)}}}
  end

  test "shows the current card with its topic and session", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#session #session-card[data-step-id='#{step.id}']")
    assert has_element?(view, "#session-card-topic", ~r/^\s*Getting started\s*$/)
    assert session_line?(view, "1 of 1", "1 of 5", "to try it out")
    assert has_element?(view, "#session-card-idea", "The idea for topic 1, session 1.")
    assert has_element?(view, "#session-card-task", "The task for topic 1, session 1.")
    assert has_element?(view, "#session-card-question", "The question for topic 1, session 1?")
    assert has_element?(view, "#session-card-badge[data-status=cached]", "Saved card")
    assert has_element?(view, "#session-card-choice-2[phx-value-step='#{step.id}']")
    refute has_element?(view, "#session-card-choice-0[disabled]")

    render_async(view, 2_000)
    assert calls(:step_syllabus) == 0
    assert calls(:topic_cards) == 0
  end

  test "picking a choice reveals the result and survives a reload", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    # the tally waits for a pick
    refute has_element?(view, "#session-card-tally")

    view |> element("#session-card-choice-1") |> render_click()

    assert has_element?(view, "#session-card-choice-1[data-state=right][disabled]")
    assert has_element?(view, "#session-card-result", "Right.")
    # then says what it counts, inside the result line
    assert has_element?(view, "#session-card-result #session-card-tally", "right in this topic.")
    assert reading?(view, "#session-card-tally", "1 of 1")
    # the pressed button is disabled now, so focus goes to what it revealed
    assert has_element?(view, "#session-card-result[tabindex='-1']")
    assert_push_event(view, "focus", %{to: "#session-card-result"})

    assert {:ok, %{coach: %{"answers" => %{"0.0" => 1}}}} = Paths.get_step(scope, step.id)

    {:ok, view, _html} = live(conn, ~p"/today")
    assert has_element?(view, "#session-card-choice-1[data-state=right][disabled]")
    assert has_element?(view, "#session-card-result", "Right.")
  end

  test "Log moves to the next card", %{conn: conn, scope: scope, step: step, today: today} do
    {:ok, _} = Paths.log_session(scope, step.id, 20, today)
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#session-card-topic", "Core ideas")
    assert session_line?(view, "1 of 2", "2 of 5", "to try it out")

    render_click(element(view, "#log-session"))

    assert has_element?(view, "#session-card-topic", "Core ideas")
    assert session_line?(view, "2 of 2", "2 of 5", "to put it to use")
    assert has_element?(view, "#session-card-idea", "The idea for topic 2, session 2.")
    refute has_element?(view, "#session-card [data-state]")
  end

  test "the last card of a batch prefetches the next batch", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    forget(scope, step, "1.0")
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    # topic 1 has one session, so this card ends its batch; the card shows meanwhile
    assert has_element?(view, "#session-card-idea", "The idea for topic 1, session 1.")
    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert %{"1.0" => %{"cards" => [_, _]}} = stored_cards(scope, step)
    assert calls(:topic_cards) == 0
    assert calls(:step_syllabus) == 0
  end

  test "Mark done lands on a ready card when the next step was prefetched", %{
    conn: conn,
    scope: scope,
    second: second
  } do
    coach_notes_fixture(scope)
    forget(scope, second)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :step_syllabus, _}, 2_000
    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)
    assert calls(:step_syllabus) == 0

    html = view |> element("#mark-done") |> render_click()

    # the click's own render already holds the next step's card, not a skeleton
    document = LazyHTML.from_fragment(html)

    assert document
           |> LazyHTML.query("#session-card[data-step-id='#{second.id}'] #session-card-idea")
           |> Enum.count() == 1

    assert document |> LazyHTML.query("#session-card-skeleton") |> Enum.count() == 0
    assert has_element?(view, "#session-card-badge[data-status=ai]")

    settle(view)
    assert calls(:step_syllabus) == 0
  end

  test "a fresh step asks for its syllabus, then its cards", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    # nothing stored for the current step; the rest stored, so its calls
    # alone share the test's one database connection
    coach_notes_fixture(scope)
    forget(scope, step)

    script_llm(self(), %{
      step_syllabus: fn request ->
        receive do
          :go -> Fake.complete(request)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")

    # its topic list, held
    assert_receive {:llm_call, :step_syllabus, pid}, 2_000

    assert has_element?(view, "#session-card[aria-busy=true] #session-card-skeleton")

    assert has_element?(
             view,
             "#session-card-badge[data-status=loading]",
             "Planning #{step.name}'s topics"
           )

    refute has_element?(view, "#session-card-topic")
    # the step and its actions work meanwhile
    assert has_element?(view, "#mark-done")
    refute_received {:llm_call, :topic_cards, _}

    send(pid, :go)
    render_async(view, 2_000)

    # then the batch holding its card, and the one after it
    assert_receive {:llm_call, :topic_cards, _}, 2_000
    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-topic", "Function components and assigns")
    assert reading?(view, "#session-card-session", "1 of 5")

    assert has_element?(view, "#session-card-badge[data-status=ai]")
    assert has_element?(view, "#session-card-idea", "A function component is a function")
    assert has_element?(view, "#session-card-check")
    assert calls(:step_syllabus) == 0
    assert calls(:topic_cards) == 0
  end

  test "a failed syllabus shows the standard session and makes no cards call", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    forget(scope, step)
    script_llm(self(), %{step_syllabus: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :step_syllabus, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-badge[data-status=fallback]", "Standard session")
    assert has_element?(view, "#session-card-badge", "AI is overloaded")
    assert has_element?(view, "#session-card-topic", "Getting started")
    assert reading?(view, "#session-card-session", "1 of 5")
    # a fact for the idea, a routine for the task, the official docs named
    assert has_element?(view, "#session-card-idea", "#{step.name} is installed")

    assert has_element?(
             view,
             "#session-card-task",
             "Find the pages on getting started in the official #{step.name} docs"
           )

    refute has_element?(view, "#session-card-doc")
    assert has_element?(view, "#session-card-reflect")
    refute has_element?(view, "#session-card-check")
    assert calls(:topic_cards) == 0

    # a fallback is never stored, so the next load asks again
    assert {:ok, %{coach: coach}} = Paths.get_step(scope, step.id)
    refute Map.has_key?(coach, "syllabus")
    {:ok, view, _html} = live(conn, ~p"/today")
    assert_receive {:llm_call, :step_syllabus, _}, 2_000
    settle(view)
    assert calls(:topic_cards) == 0
  end

  @tag :capture_log
  test "a model call that crashes shows the standard session", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    forget(scope, step)
    script_llm(self(), %{step_syllabus: fn _ -> raise "boom" end})
    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :step_syllabus, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-badge[data-status=fallback]", "Standard session")
    assert has_element?(view, "#session-card-badge", CoachText.reason(:unavailable))
    assert has_element?(view, "#session-card-topic", "Getting started")
    assert has_element?(view, "#session-card-reflect")
    assert calls(:topic_cards) == 0
  end

  # The facade catches a crash in the model call (above), so Today's own
  # crash path runs only when the coach task itself dies, a coach bug. An
  # answer whose model can't be stored as JSON makes the task raise as it
  # stores the cards.
  @tag :capture_log
  test "a cards task that dies shows the standard session", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    forget(scope, step, "0.0")

    script_llm(self(), %{
      topic_cards: fn request ->
        {:ok, response} = Fake.complete(request)
        {:ok, %{response | model: {:not, :json}}}
      end
    })

    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-badge[data-status=fallback]", "Standard session")
    assert has_element?(view, "#session-card-badge", CoachText.reason(:unavailable))
    assert has_element?(view, "#session-card-topic", "Getting started")
    refute has_element?(view, "#session-card-check")
    refute Map.has_key?(stored_cards(scope, step), "0.0")
  end

  test "an invalid cards answer shows the standard session", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    {:ok, _} = Paths.put_step_coach(scope, step.id, %{"cards" => nil})
    script_llm(self(), %{topic_cards: fn _ -> two_choice_cards() end})
    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-badge[data-status=fallback]", "Standard session")
    assert has_element?(view, "#session-card-badge", "AI answer failed checks")
    assert has_element?(view, "#session-card-reflect")
    refute has_element?(view, "#session-card-check")
    refute has_element?(view, "button[phx-click=pick_choice]")
    assert stored_cards(scope, step) == %{}
  end

  test ":throttled shows its reason on the badge", %{conn: conn, scope: scope, step: step} do
    coach_notes_fixture(scope)
    {:ok, _} = Paths.put_step_coach(scope, step.id, %{"cards" => nil})
    script_llm(self(), %{topic_cards: fn _ -> error(:throttled) end})
    {:ok, view, _html} = live(conn, ~p"/today")

    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert has_element?(view, "#session-card-badge[data-status=fallback]", "Standard session")

    assert has_element?(
             view,
             "#session-card-badge",
             "Too many AI requests. Try again in a few minutes"
           )
  end

  test "a pick for an old card is ignored", %{
    conn: conn,
    scope: scope,
    step: step,
    second: second,
    today: today
  } do
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    assert reading?(view, "#session-card-session", "1 of 1")

    # another tab logs a session: the page moves to the next card
    {:ok, _} = Paths.log_session(scope, step.id, 20, today)
    _ = render(view)
    assert reading?(view, "#session-card-session", "2 of 5")

    # a press on the card that was on screen before
    render_click(view, "pick_choice", %{
      "step" => step.id,
      "topic" => "0",
      "card" => "0",
      "index" => "1"
    })

    # nor one for another step, or one that isn't a choice
    for params <- [
          %{"step" => second.id, "topic" => "1", "card" => "0", "index" => "1"},
          %{"step" => step.id, "topic" => "1", "card" => "0", "index" => "-1"},
          %{"step" => step.id, "topic" => "1", "card" => "0", "index" => "9"},
          %{"step" => step.id, "topic" => "1", "card" => "0", "index" => "one"},
          %{"step" => step.id, "topic" => "1", "card" => "0"}
        ] do
      render_click(view, "pick_choice", params)
    end

    refute has_element?(view, "#session-card [data-state]")
    assert {:ok, %{coach: coach}} = Paths.get_step(scope, step.id)
    refute Map.has_key?(coach, "answers")

    # the first pick stands: a second press changes nothing
    view |> element("#session-card-choice-0") |> render_click()

    render_click(view, "pick_choice", %{
      "step" => step.id,
      "topic" => "1",
      "card" => "0",
      "index" => "1"
    })

    assert has_element?(view, "#session-card-choice-0[data-state=wrong]")
    assert has_element?(view, "#session-card-choice-1[data-state=missed]")

    assert {:ok, %{coach: %{"answers" => %{"1.0" => 0} = answers}}} =
             Paths.get_step(scope, step.id)

    assert map_size(answers) == 1
  end

  test "a new session length moves the card and fetches what's missing", %{
    conn: conn,
    scope: scope,
    step: step,
    today: today
  } do
    # 40 minutes in: at 20-minute sessions that is topic 2's last card
    {:ok, _} = Paths.log_session(scope, step.id, 40, today)
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")
    assert session_line?(view, "2 of 2", "2 of 5", "to put it to use")

    # At 5 minutes the step is 22 sessions, the stored topics [1, 2, 1, 1, 1]
    # fitted to [4, 7, 4, 4, 3]: 40 minutes in is topic 2's card 5, in its
    # second batch, which nothing stored yet
    {:ok, _profile} = Profiles.save_profile(scope, %{"session_minutes" => 5})
    _ = render(view)

    assert has_element?(view, "#session-card-topic", "Core ideas")
    assert session_line?(view, "5 of 7", "2 of 5", "for practice")
    assert_receive {:llm_call, :topic_cards, _}, 2_000
    settle(view)

    assert %{"1.1" => %{"cards" => [_, _, _]}} = stored_cards(scope, step)
    assert has_element?(view, "#session-card-badge[data-status=ai]")
    assert has_element?(view, "#session-card-check")
    assert calls(:topic_cards) == 0

    # a reload finds it all stored
    {:ok, view, _html} = live(conn, ~p"/today")
    assert session_line?(view, "5 of 7", "2 of 5", "for practice")
    assert has_element?(view, "#session-card-badge[data-status=cached]")
    render_async(view, 2_000)
    assert calls(:topic_cards) == 0
    assert calls(:step_syllabus) == 0
  end

  test "the coach notes sit behind Reference and Try this is gone", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)

    notes = %{
      "carries_over" => [
        %{"from" => "reactjs", "note" => "Components map to function components."}
      ],
      "differs" => ["State lives on the server."],
      "pitfalls" => ["Large lists in assigns."],
      "adjust" => %{"action" => "shorten", "pct" => 20, "reason" => "You know components."},
      "micro_task" => "Build a counter.",
      "doc_links" => [%{"title" => "Ecto docs", "url" => "https://hexdocs.pm/ecto"}]
    }

    {:ok, _} = Paths.put_step_coach(scope, step.id, %{"notes" => notes, "model" => "fixture"})
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    # the step, its card, the coach's notes, then the missed day
    assert has_element?(view, "#session > article[aria-current=step] + #session-card")
    assert has_element?(view, "#session-card + #coach-notes + #missed")

    assert has_element?(view, "#coach-notes-adjust", "This step could take about")
    assert has_element?(view, "#coach-notes-more-toggle[aria-expanded=false]", "Reference")

    assert has_element?(
             view,
             "#coach-notes-more #coach-notes-carries",
             "Components map to function components."
           )

    assert has_element?(
             view,
             "#coach-notes-more #coach-notes-differs",
             "State lives on the server."
           )

    assert has_element?(
             view,
             "#coach-notes-more #coach-notes-pitfalls",
             "Large lists in assigns."
           )

    assert has_element?(view, ~s|#coach-notes-more a[href="https://hexdocs.pm/ecto"]|)

    refute has_element?(view, "#coach-notes-task")
    refute has_element?(view, "#coach-notes", "Try this")
    refute has_element?(view, "#coach-notes", "Build a counter.")

    # a notice comes under the card, above the notes
    render_click(element(view, "#log-session"))
    assert has_element?(view, "#session-card + #notice + #coach-notes")
  end

  test "notes with nothing to add beside the card show no zone at all", %{
    conn: conn,
    scope: scope
  } do
    # the fixture's notes keep the estimate and offer only a micro-task,
    # which the card's own task replaces
    coach_notes_fixture(scope)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#session-card")
    refute has_element?(view, "#coach-notes")
    assert has_element?(view, "#session-card + #missed")
  end

  test "with the AI off, the notes leave the AI-off chip to the card", %{
    conn: conn,
    scope: scope,
    step: step
  } do
    coach_notes_fixture(scope)
    reference_notes_fixture(scope, step.id)
    forget(scope, step)

    script_llm(self(), %{
      step_syllabus: fn _ -> error(:overloaded) end,
      transfer_notes: fn _ -> error(:overloaded) end
    })

    {:ok, view, _html} = live(conn, ~p"/today")
    settle(view)
    assert has_element?(view, "#session-card-badge[data-status=fallback]", "AI is overloaded")

    # a stored answer isn't a warning, so it keeps its own chip
    assert has_element?(view, "#coach-notes-badge[data-status=cached]")

    # asking again fails too: the notes say nothing the card's chip doesn't
    view |> element("#coach-notes-refresh") |> render_click()
    render_async(view, 2_000)

    refute has_element?(view, "#coach-notes-badge")
    assert has_element?(view, "#coach-notes-refresh", "Ask for new notes")
    assert has_element?(view, "#coach-notes-more", "State lives on the server.")
  end
end
