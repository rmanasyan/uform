defmodule UformWeb.ProgressCoachTest do
  @moduledoc """
  The coach's explanation of a replan on Progress (C5): the active version's
  summary, where it came from, and what shows when the model fails.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.{Paths, Profiles}
  alias UformWeb.PlanText

  setup :register_and_log_in_user

  # Version 2 drops Docker, so it has a diff to explain.
  defp replanned(scope) do
    today = Date.utc_today()
    path_fixture(scope, today)
    {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
    {:ok, v2} = Paths.generate(scope, today)
    v2 = Enum.find(Paths.list_versions(scope), &(&1.id == v2.id))
    coach_notes_fixture(scope)
    v2
  end

  defp calls(kind) do
    receive do
      {:llm_call, ^kind, _pid} -> 1 + calls(kind)
    after
      0 -> 0
    end
  end

  test "the active version shows the AI explanation above its diff", %{conn: conn, scope: scope} do
    replanned(scope)
    script_llm(self())

    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    assert has_element?(view, "#version-2 #replan-explanation [data-status=ai]")
    assert has_element?(view, "#replan-explanation", "drops Docker")

    html = view |> element("#version-2") |> render()
    assert :binary.match(html, "replan-explanation") < :binary.match(html, "Removed")
    refute has_element?(view, "#version-1 #replan-explanation")
  end

  test "while the call runs the badge loads over a skeleton, once per version", %{
    conn: conn,
    scope: scope
  } do
    replanned(scope)

    script_llm(self(), %{
      explain_replan: fn _ ->
        receive do
          :go -> {:ok, response(:explain_replan)}
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/progress")
    assert_receive {:llm_call, :explain_replan, pid}

    assert has_element?(view, "#replan-explanation [data-status=loading]")
    assert has_element?(view, "#replan-explanation[aria-busy=true]")

    # a reload mid-call neither asks again nor flickers back
    send(view.pid, {:path_changed, "other"})
    send(view.pid, {:profile_changed, "other"})
    assert has_element?(view, "#replan-explanation [data-status=loading]")

    send(pid, :go)
    render_async(view)
    assert has_element?(view, "#replan-explanation [data-status=ai]")
    assert has_element?(view, "#replan-explanation[aria-busy=false]")

    send(view.pid, {:path_changed, "other"})
    assert has_element?(view, "#replan-explanation [data-status=ai]")
    assert calls(:explain_replan) == 0
  end

  test "a failed call shows the summary from the diff and the reason", %{
    conn: conn,
    scope: scope
  } do
    v2 = replanned(scope)
    script_llm(self(), %{explain_replan: fn _ -> error(:timeout) end})

    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    assert has_element?(view, "#replan-explanation [data-status=fallback]", "Standard summary")
    assert has_element?(view, "#replan-explanation", "AI took too long")

    names = PlanText.names(Profiles.graph(scope))
    [first | _] = PlanText.replan_sentences(v2.diff, names)
    assert has_element?(view, "#replan-explanation", first)
    # the diff below still shows
    assert has_element?(view, "#version-2", "Removed")
  end

  test "a stored explanation shows at once without a call", %{conn: conn, scope: scope} do
    v2 = replanned(scope)

    {:ok, _} =
      Paths.put_path_coach(scope, v2.id, %{"explanation" => ["Saved for later."], "model" => "m"})

    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    assert has_element?(view, "#replan-explanation [data-status=cached]")
    assert has_element?(view, "#replan-explanation", "Saved for later.")
    refute_received {:llm_call, :explain_replan, _}
  end

  test "an older version shows only its stored explanation, with no call", %{
    conn: conn,
    scope: scope
  } do
    v2 = replanned(scope)
    {:ok, _} = Paths.put_path_coach(scope, v2.id, %{"explanation" => ["Done."], "model" => "m"})

    # a third version: v2 becomes the older one, with a stored explanation
    {:ok, _} = Profiles.exclude_goal_skill(scope, "sql")
    {:ok, v3} = Paths.generate(scope, Date.utc_today())
    assert v3.version == 3
    {:ok, _} = Paths.put_path_coach(scope, v3.id, %{"explanation" => ["Third."], "model" => "m"})

    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    assert has_element?(view, "#version-2 [id^=replan-explanation]", "Done.")
    assert has_element?(view, "#version-3 #replan-explanation", "Third.")
    refute_received {:llm_call, :explain_replan, _}
  end

  test "an older version without a stored explanation shows none", %{conn: conn, scope: scope} do
    replanned(scope)
    {:ok, _} = Profiles.exclude_goal_skill(scope, "sql")
    {:ok, v3} = Paths.generate(scope, Date.utc_today())
    {:ok, _} = Paths.put_path_coach(scope, v3.id, %{"explanation" => ["Third."], "model" => "m"})

    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    refute has_element?(view, "#version-2 [id^=replan-explanation]")
    refute_received {:llm_call, :explain_replan, _}
  end

  test "a user with only version 1 gets no explanation and no call", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)
    script_llm(self())

    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)

    refute has_element?(view, "[id^=replan-explanation]")
    refute_received {:llm_call, :explain_replan, _}
  end
end
