defmodule UformWeb.PathCoachTest do
  @moduledoc """
  The coach's transfer notes on Path (C5): per step, on demand, one call per
  opening.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths

  setup :register_and_log_in_user

  setup %{scope: scope} do
    path = path_fixture(scope, Date.utc_today())
    pending = Enum.filter(path.steps, &(&1.status == :pending))
    %{path: path, first: hd(pending), second: Enum.at(pending, 1)}
  end

  test "opening coach notes asks once and shows them", %{conn: conn, second: step} do
    script_llm(self(), %{
      transfer_notes: fn _request ->
        receive do
          :go -> {:ok, response(:transfer_notes)}
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/path")

    refute has_element?(view, "#notes-#{step.id}")
    assert has_element?(view, "#notes-toggle-#{step.id}[aria-expanded=false]", "Coach notes")

    view |> element("#notes-toggle-#{step.id}") |> render_click()
    assert has_element?(view, "#notes-toggle-#{step.id}[aria-expanded=true]", "Coach notes")
    assert_receive {:llm_call, :transfer_notes, pid}

    assert has_element?(
             view,
             "#notes-#{step.id}[data-step-id='#{step.id}'] [data-status=loading]"
           )

    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#notes-#{step.id}-badge[data-status=ai]")
    assert has_element?(view, "#notes-#{step.id}", "Build a counter LiveView")

    # closing and reopening keeps the answer, with no new call
    view |> element("#notes-toggle-#{step.id}") |> render_click()
    refute has_element?(view, "#notes-#{step.id}")
    view |> element("#notes-toggle-#{step.id}") |> render_click()
    assert has_element?(view, "#notes-#{step.id}-badge[data-status=ai]")
    refute_received {:llm_call, :transfer_notes, _}
  end

  test "stored notes open without a call", %{conn: conn, scope: scope, second: step} do
    script_llm(self())

    {:ok, _} =
      Paths.put_step_coach(scope, step.id, %{
        "notes" => %{
          "carries_over" => [],
          "differs" => ["Stored difference."],
          "pitfalls" => [],
          "adjust" => %{"action" => "skip", "pct" => 0, "reason" => "You know it."},
          "micro_task" => "Stored task.",
          "doc_links" => [%{"title" => "Bad", "url" => "javascript:alert(1)"}]
        },
        "model" => "claude-opus-5-5"
      })

    {:ok, view, _html} = live(conn, ~p"/path")
    view |> element("#notes-toggle-#{step.id}") |> render_click()
    render_async(view)

    assert has_element?(view, "#notes-#{step.id}-badge[data-status=cached]")
    assert has_element?(view, "#notes-#{step.id}", "Stored difference.")
    assert has_element?(view, "#notes-#{step.id}", "You may know this already")
    refute has_element?(view, "#notes-#{step.id} a")
    refute_received {:llm_call, :transfer_notes, _}
  end

  test "a failed call shows standard notes with the reason, and ask again retries", %{
    conn: conn,
    second: step
  } do
    script_llm(self(), %{transfer_notes: fn _ -> error(:rate_limited) end})
    {:ok, view, _html} = live(conn, ~p"/path")

    view |> element("#notes-toggle-#{step.id}") |> render_click()
    render_async(view)

    assert has_element?(view, "#notes-#{step.id}-badge[data-status=fallback]", "Standard notes")
    assert has_element?(view, "#notes-#{step.id}-badge", "AI is rate limited")

    script_llm(self())
    view |> element("#notes-#{step.id}-refresh") |> render_click()
    render_async(view)

    assert has_element?(view, "#notes-#{step.id}-badge[data-status=ai]")
  end

  test "toggling twice quickly makes one call", %{conn: conn, second: step} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/path")

    render_click(view, "toggle_notes", %{"id" => step.id})
    render_click(view, "toggle_notes", %{"id" => step.id})
    render_click(view, "toggle_notes", %{"id" => step.id})
    render_async(view)

    assert has_element?(view, "#notes-#{step.id}-badge[data-status=ai]")
    assert Enum.count(1..5, fn _ -> receive_call() end) == 1
  end

  test "ids that aren't open, pending steps of the path are ignored", %{
    conn: conn,
    scope: scope,
    first: done,
    second: skipped,
    path: path
  } do
    closed =
      Enum.find(path.steps, &(&1.status == :pending and &1.id not in [done.id, skipped.id]))

    {:ok, _} = Paths.complete_step(scope, done.id)
    {:ok, _} = Paths.skip_step(scope, skipped.id)
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/path")

    # real steps that aren't valid targets (done, skipped), a missing id, a
    # random id, and "ask again" on a pending step whose notes are closed
    for id <- [done.id, skipped.id, Ecto.UUID.generate()] do
      render_click(view, "toggle_notes", %{"id" => id})
      render_click(view, "refresh_notes", %{"id" => id})
    end

    render_click(view, "toggle_notes", %{})
    render_click(view, "refresh_notes", %{"id" => closed.id})
    render_async(view)

    assert has_element?(view, "#steps")
    refute has_element?(view, "[id^=notes-][data-step-id]")
    refute_received {:llm_call, :transfer_notes, _}
  end

  test "ask again keeps the notes on screen while it runs", %{conn: conn, second: step} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/path")
    view |> element("#notes-toggle-#{step.id}") |> render_click()
    render_async(view)

    script_llm(self(), %{transfer_notes: fn _ -> error(:timeout) end})
    html = view |> element("#notes-#{step.id}-refresh") |> render_click()

    document = LazyHTML.from_fragment(html)

    assert document |> LazyHTML.query("#notes-#{step.id}-refresh[aria-busy=true]") |> Enum.count() ==
             1

    assert document |> LazyHTML.query("#notes-#{step.id}-task") |> Enum.count() == 1

    render_async(view)
    assert has_element?(view, "#notes-#{step.id}-badge[data-status=cached]", "AI took too long")
  end

  test "a skipped step has no notes toggle", %{conn: conn, scope: scope, first: step} do
    script_llm(self())
    {:ok, _} = Paths.skip_step(scope, step.id)
    {:ok, view, _html} = live(conn, ~p"/path")

    refute has_element?(view, "#notes-toggle-#{step.id}")
    render_click(view, "toggle_notes", %{"id" => step.id})
    render_async(view)

    refute has_element?(view, "#notes-#{step.id}")
    refute_received {:llm_call, :transfer_notes, _}
  end

  defp receive_call do
    receive do
      {:llm_call, :transfer_notes, _} -> true
    after
      0 -> false
    end
  end
end
