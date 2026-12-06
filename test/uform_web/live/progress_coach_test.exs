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

  describe "the standard summary and retry" do
    test "the summary is plain text beside its badge, not an AI block", %{
      conn: conn,
      scope: scope
    } do
      replanned(scope)
      script_llm(self(), %{explain_replan: fn _ -> error(:timeout) end})

      {:ok, view, _html} = live(conn, ~p"/progress")
      render_async(view)

      assert has_element?(view, "#replan-explanation-text.text-ink-muted")
      refute has_element?(view, "#replan-explanation.bg-ai-soft")
      assert has_element?(view, "#replan-explanation-refresh", "Ask again")

      assert has_element?(
               view,
               ~s|#replan-explanation-refresh[aria-label="Ask again: version 2"]|
             )
    end

    test "the summary sits under the badge row at a reading measure, as the AI text does", %{
      conn: conn,
      scope: scope
    } do
      replanned(scope)
      script_llm(self(), %{explain_replan: fn _ -> error(:timeout) end})

      {:ok, view, _html} = live(conn, ~p"/progress")
      render_async(view)

      # the row holds the badge and Ask again only, so Ask again never takes
      # a line of its own beside a long summary, and wraps under the badge
      # on phones (pulled back by its padding) as Today's does
      assert has_element?(view, "#replan-explanation-head #replan-explanation-badge")
      refute has_element?(view, "#replan-explanation-head #replan-explanation-text")
      assert has_element?(view, "#replan-explanation-head.justify-between.max-sm\\:gap-x-7")

      assert has_element?(
               view,
               "#replan-explanation-head #replan-explanation-refresh.max-sm\\:-ml-4"
             )

      refute has_element?(view, "#replan-explanation-refresh.ml-auto")
      assert has_element?(view, "#replan-explanation-text.max-w-\\[54ch\\].text-ink-muted")
    end

    test "Ask again keeps the summary shown while it runs, then shows the answer", %{
      conn: conn,
      scope: scope
    } do
      replanned(scope)
      counter = start_supervised!({Agent, fn -> 0 end})

      script_llm(self(), %{
        explain_replan: fn _ ->
          if Agent.get_and_update(counter, &{&1, &1 + 1}) == 0 do
            error(:timeout)
          else
            receive do
              :go -> {:ok, response(:explain_replan)}
            end
          end
        end
      })

      {:ok, view, _html} = live(conn, ~p"/progress")
      render_async(view)
      assert_received {:llm_call, :explain_replan, _}
      assert has_element?(view, "#replan-explanation [data-status=fallback]")

      view |> element("#replan-explanation-refresh") |> render_click()
      # a second press mid-call changes nothing
      view |> element("#replan-explanation-refresh") |> render_click()
      assert_receive {:llm_call, :explain_replan, pid}

      assert has_element?(view, "#replan-explanation[aria-busy=true]")
      assert has_element?(view, "#replan-explanation-refresh[aria-busy=true][data-busy-server]")
      assert has_element?(view, "#replan-explanation-text", "Docker")

      send(pid, :go)
      render_async(view)

      assert has_element?(view, "#replan-explanation [data-status=ai]")
      refute has_element?(view, "#replan-explanation-refresh")
      assert has_element?(view, "#replan-explanation.bg-ai-soft")
      refute_received {:llm_call, :explain_replan, _}
    end

    test "a saved answer with a reason can be asked again, a fresh one cannot", %{
      conn: conn,
      scope: scope
    } do
      v2 = replanned(scope)

      {:ok, _} =
        Paths.put_path_coach(scope, v2.id, %{"explanation" => ["Saved."], "model" => "m"})

      script_llm(self(), %{explain_replan: fn _ -> error(:overloaded) end})

      {:ok, view, _html} = live(conn, ~p"/progress")
      refute has_element?(view, "#replan-explanation-refresh")

      render_hook(view, "refresh_explanation", %{"id" => v2.id})

      render_async(view)

      assert has_element?(view, "#replan-explanation [data-status=cached]", "AI is overloaded")
      assert has_element?(view, "#replan-explanation-text", "Saved.")
      assert has_element?(view, "#replan-explanation-refresh")
    end

    test "an id that isn't the active version is ignored", %{conn: conn, scope: scope} do
      replanned(scope)
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/progress")
      render_async(view)
      assert_received {:llm_call, :explain_replan, _}

      [v1] = Enum.filter(Paths.list_versions(scope), &(&1.version == 1))
      render_hook(view, "refresh_explanation", %{"id" => v1.id})
      render_hook(view, "refresh_explanation", %{"id" => Ecto.UUID.generate()})
      render_hook(view, "refresh_explanation", %{})
      render_hook(view, "refresh_explanation", %{"id" => 5})
      assert has_element?(view, "#replan-explanation [data-status=ai]")
      refute_received {:llm_call, :explain_replan, _}
    end
  end

  test "the loading box has the answer's shape, and the container is a polite live region", %{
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
    assert has_element?(view, "#replan-explanation[aria-live=polite] .skeleton.sm\\:hidden")
    assert has_element?(view, "#replan-explanation .max-w-\\[54ch\\]")
    send(pid, :go)
    render_async(view)
    refute has_element?(view, "#replan-explanation .skeleton")
  end

  test "sentences are joined without a trailing space", %{conn: conn, scope: scope} do
    v2 = replanned(scope)

    {:ok, _} =
      Paths.put_path_coach(scope, v2.id, %{"explanation" => ["One.", "Two."], "model" => "m"})

    script_llm(self())

    {:ok, view, _html} = live(conn, ~p"/progress")
    html = view |> element("#replan-explanation-text") |> render()
    text = html |> LazyHTML.from_fragment() |> LazyHTML.text()
    # exactly one space between the sentences, none after the last
    assert text == "One. Two."
  end

  test "a replan clears the superseded version's live state", %{conn: conn, scope: scope} do
    replanned(scope)
    script_llm(self(), %{explain_replan: fn _ -> error(:timeout) end})

    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view)
    assert has_element?(view, "#version-2 #replan-explanation [data-status=fallback]")

    {:ok, _} = Profiles.exclude_goal_skill(scope, "sql")
    {:ok, v3} = Paths.generate(scope, Date.utc_today())
    assert v3.version == 3
    render_async(view)

    assert has_element?(view, "#version-3 #replan-explanation")
    refute has_element?(view, "#version-2 [id^=replan-explanation]")
  end
end
