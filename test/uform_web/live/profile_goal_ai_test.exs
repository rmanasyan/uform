defmodule UformWeb.ProfileGoalAiTest do
  @moduledoc """
  The goal step's "Describe it" form (C5): free text is read by the coach,
  the answer shows where it came from, and Build / Save adopt it.
  """
  use UformWeb.ConnCase, async: true

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.LLM.Fake
  alias Uform.Paths
  alias Uform.Planning.Target
  alias Uform.Profiles

  setup :register_and_log_in_user

  defp describe_goal(view, text) do
    view |> form("#describe-goal-form", %{"describe" => %{"text" => text}}) |> render_submit()
  end

  test "describing a goal proposes skills, and Build my path uses them", %{
    conn: conn,
    scope: scope
  } do
    script_llm(self(), %{
      interpret_goal: fn request ->
        receive do
          :go -> Fake.complete(request)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/profile")

    view |> form("#skill-search-form", %{"q" => "react"}) |> render_change()
    view |> element("#add-skill-reactjs") |> render_click()
    view |> form("#skills-form") |> render_submit()
    assert_patch(view, ~p"/profile?step=goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    assert_receive {:llm_call, :interpret_goal, pid}
    assert has_element?(view, "#goal-proposal [data-status=loading]")
    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#goal-proposal [data-status=ai]")
    assert has_element?(view, "#proposal-skill-elixir")
    assert has_element?(view, "#goal-proposal-option[checked]")
    assert has_element?(view, "#proposal-unknown")
    assert has_element?(view, "#proposal-unknown", "after you build your path")

    view |> form("#goal-form") |> render_submit()
    assert_patch(view, ~p"/profile?step=availability")

    assert {:error, {:live_redirect, %{to: "/path"}}} =
             view |> form("#availability-form") |> render_submit()

    assert %{active_goal: %{source: :ai}} = Profiles.get_profile(scope)
    assert Paths.active_path(scope).version == 1
  end

  test "when the AI fails, keywords match and say so", %{conn: conn, scope: scope} do
    # another template saved, so the described goal is a new one
    profile_fixture(scope)
    goal_fixture(scope, "devops-engineer")
    {:ok, _v1} = Paths.generate(scope, ~D[2026-12-07])
    script_llm(self(), %{interpret_goal: fn _ -> error(:timeout) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "I want to be an Elixir backend developer")
    render_async(view)

    assert has_element?(view, "#goal-proposal [data-status=fallback]", "Matched by keywords")
    assert has_element?(view, "#goal-proposal [data-status=fallback]", "AI took too long")
    assert has_element?(view, "#goal-proposal-option[checked]")

    view |> form("#goal-form") |> render_submit()

    assert %{active_goal: %{source: :keywords}} = Profiles.get_profile(scope)
    assert Paths.active_path(scope).version == 2
    refute has_element?(view, "#goal-proposal")
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    assert has_element?(view, "#save-row-goal:not([data-unsaved])")
  end

  test "describing the saved goal says so and keeps it picked", %{conn: conn, scope: scope} do
    path_fixture(scope, ~D[2026-12-07])
    script_llm(self(), %{interpret_goal: fn _ -> error(:timeout) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "I want to be an Elixir backend developer")
    render_async(view)

    # where the reading came from still shows, but there is nothing to pick:
    # saving can't swap the template for an equal goal of its own
    assert has_element?(view, "#goal-proposal [data-status=fallback]", "Matched by keywords")
    assert has_element?(view, "#proposal-saved", "Elixir Backend Developer")
    assert has_element?(view, "#proposal-saved", "is already your goal.")
    refute has_element?(view, "#goal-proposal-option")
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    # nothing unsaved: Save rests
    assert has_element?(view, "#save-goal[disabled]")
    assert %{active_goal: %{source: :template}} = Profiles.get_profile(scope)

    # still true once another goal is picked: it claims nothing about saving
    view |> form("#goal-form", %{"goal" => "frontend-developer"}) |> render_change()
    refute has_element?(view, "#proposal-saved", "nothing to change")
  end

  test "a saved goal that only shares the template's title is not the template", %{
    conn: conn,
    scope: scope
  } do
    # an adopted AI reading titled like the template, with skills of its own
    path_fixture(scope, ~D[2026-12-07])

    {:ok, _goal} =
      Profiles.set_goal(
        scope,
        %{kind: :role, title: "Elixir Backend Developer", description: "Elixir", source: :ai},
        [%Target{key: "elixir", level: 4, importance: :core, origin: :ai}]
      )

    script_llm(self(), %{interpret_goal: fn _ -> error(:timeout) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "I want to be an Elixir backend developer")
    render_async(view)

    # the keyword reading is the template, a real change from the saved goal
    refute has_element?(view, "#proposal-saved")
    assert has_element?(view, "#goal-proposal-option[checked]")
  end

  test "a proposal picked when its template is saved elsewhere is the saved goal", %{
    conn: conn,
    scope: scope
  } do
    profile_fixture(scope)
    goal_fixture(scope, "devops-engineer")
    {:ok, _v1} = Paths.generate(scope, ~D[2026-12-07])
    script_llm(self(), %{interpret_goal: fn _ -> error(:timeout) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "I want to be an Elixir backend developer")
    render_async(view)
    assert has_element?(view, "#goal-proposal-option[checked]")

    # another tab saves the template the proposal is
    goal_fixture(scope, "elixir-backend-developer")
    {:ok, _v2} = Paths.generate(scope, ~D[2026-12-07])

    assert has_element?(view, "#proposal-saved")
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    assert has_element?(view, "#save-goal[disabled]")

    # nor can a crafted pick bring the radio's choice back
    render_change(view, "pick_goal", %{"goal" => "proposal"})
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    assert has_element?(view, "#save-goal[disabled]")
  end

  test "unknown terms link to Gaps in edit mode", %{conn: conn, scope: scope} do
    path_fixture(scope, ~D[2026-12-07])
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    render_async(view)

    assert has_element?(view, "#proposal-unknown a[href='/gaps']")
  end

  test "nothing matches", %{conn: conn, scope: scope} do
    path_fixture(scope, ~D[2026-12-07])
    script_llm(self(), %{interpret_goal: fn _ -> error(:unavailable) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "asdf qwerty")
    render_async(view)

    assert has_element?(view, "#goal-proposal [data-status=fallback]", "No match")
    refute has_element?(view, "#goal-proposal", "Matched by keywords")
    assert has_element?(view, "#goal-proposal", "couldn't match")
    refute has_element?(view, "#goal-proposal-option")

    view |> form("#goal-form", %{"goal" => "frontend-developer"}) |> render_change()
    view |> form("#goal-form") |> render_submit()
    assert %{active_goal: %{source: :template}} = Profiles.get_profile(scope)
  end

  test "after a proposal, a second describe that matches nothing keeps the saved goal", %{
    conn: conn,
    scope: scope
  } do
    path_fixture(scope, ~D[2026-12-07])

    script_llm(self(), %{
      interpret_goal: fn request ->
        if request.prompt =~ "asdf" do
          receive do
            :go -> error(:unavailable)
          end
        else
          Fake.complete(request)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    render_async(view)
    assert_receive {:llm_call, :interpret_goal, _first}
    assert has_element?(view, "#goal-proposal-option[checked]")
    assert has_element?(view, "#save-row-goal[data-unsaved] #save-goal")

    # while the second answer is on its way, nothing is picked but the saved goal
    describe_goal(view, "asdf qwerty")
    assert_receive {:llm_call, :interpret_goal, pid}
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    assert has_element?(view, "#save-row-goal:not([data-unsaved])")

    send(pid, :go)
    render_async(view)

    assert has_element?(view, "#goal-proposal [data-status=fallback]", "No match")
    assert has_element?(view, "#goal-elixir-backend-developer[checked]")
    assert has_element?(view, "#save-row-goal:not([data-unsaved])")
    assert has_element?(view, "#save-goal[disabled]")
  end

  test "a saved goal that isn't a template, with no path, is planned by Save", %{
    conn: conn,
    scope: scope
  } do
    profile_fixture(scope)
    attrs = %{kind: :project, title: "Ship it", description: "d", source: :ai}
    {:ok, _} = Profiles.set_goal(scope, attrs, [%Target{key: "elixir", level: 3, origin: :ai}])
    script_llm(self())

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")
    assert has_element?(view, "#save-goal:not([disabled])")

    view |> form("#goal-form") |> render_submit()

    refute has_element?(view, "#goal-error-message")
    assert %{version: 1} = Paths.active_path(scope)
    assert %{active_goal: %{title: "Ship it"}} = Profiles.get_profile(scope)
  end

  test "blank or long text makes no call", %{conn: conn} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "  ")
    assert has_element?(view, "#describe-goal-form", "Describe your goal")
    assert render(view) =~ "Say a little more"
    refute has_element?(view, "#goal-proposal")

    describe_goal(view, String.duplicate("a", 501))
    assert render(view) =~ "500 characters"
    refute has_element?(view, "#goal-proposal")

    refute_received {:llm_call, _, _}
  end

  test "a second submit while loading makes one call", %{conn: conn} do
    test_pid = self()

    script_llm(test_pid, %{
      interpret_goal: fn req ->
        receive do
          :release -> Fake.complete(req)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    assert_receive {:llm_call, :interpret_goal, task_pid}
    assert has_element?(view, "#goal-proposal [data-status=loading]", "Reading your goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    assert has_element?(view, "#goal-proposal [data-status=loading]")

    send(task_pid, :release)
    render_async(view)

    assert has_element?(view, "#goal-proposal [data-status=ai]")
    refute_received {:llm_call, :interpret_goal, _}
  end

  test "a crashed call still falls back", %{conn: conn} do
    script_llm(self(), %{interpret_goal: fn _ -> raise "boom" end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    capture_log(fn ->
      describe_goal(view, "I want to be an Elixir backend developer")
      render_async(view)
    end)

    assert has_element?(view, "#goal-proposal [data-status=fallback]", "Matched by keywords")
    assert has_element?(view, "#goal-proposal [data-status=fallback]", "AI is unavailable")
  end

  test "skills the learner already has are marked known", %{conn: conn} do
    script_llm(self())
    {:ok, view, _html} = live(conn, ~p"/profile")

    view |> form("#skill-search-form", %{"q" => "elix"}) |> render_change()
    view |> element("#add-skill-elixir") |> render_click()

    view
    |> form("#skills-form", %{"profile" => %{"skills" => %{"0" => %{"level" => "4"}}}})
    |> render_change()

    view |> form("#skills-form") |> render_submit()
    describe_goal(view, "Backend work in Elixir and Phoenix")
    render_async(view)

    # the level words Today and the pickers use, lower case mid-row
    assert has_element?(view, "#proposal-skill-elixir[data-known=true]", "already expert")
    refute has_element?(view, "#proposal-skill-elixir", "Already")
    assert has_element?(view, "#proposal-skill-elixir.text-ink-muted")
    refute has_element?(view, "#proposal-skill-phoenix.text-ink-muted")
    assert has_element?(view, "#proposal-skill-phoenix", "none")
    refute has_element?(view, "#proposal-skill-phoenix p:first-child", "new")
    assert has_element?(view, "#proposal-skill-phoenix[data-known=false]")
    assert has_element?(view, "#proposal-count", "5 to learn, 1 you already know")
  end

  test "a step already done counts as known in edit mode", %{conn: conn, scope: scope} do
    path = path_fixture(scope, ~D[2026-12-07])
    elixir = Enum.find(path.steps, &(&1.skill_key == "elixir"))
    assert elixir.to_level >= 3
    {:ok, _} = Paths.complete_step(scope, elixir.id)
    script_llm(self())

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")
    describe_goal(view, "Backend work in Elixir and Phoenix")
    render_async(view)

    assert has_element?(view, "#proposal-skill-elixir[data-known=true]")
    assert has_element?(view, "#proposal-count", "5 to learn, 1 you already know")
  end

  test "a keyword match names its source once, not on every row", %{conn: conn} do
    script_llm(self(), %{interpret_goal: fn _ -> error(:timeout) end})
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "I want to be an Elixir backend developer")
    render_async(view)

    assert has_element?(
             view,
             "#proposal-matched",
             "Matched the template Elixir Backend Developer"
           )

    refute has_element?(view, "#proposal-skill-elixir", "Part of")
  end

  test "the button is busy while the coach works, and errors move focus", %{conn: conn} do
    script_llm(self(), %{
      interpret_goal: fn req ->
        receive do
          :release -> Fake.complete(req)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")
    assert has_element?(view, "#goal-proposal-live[aria-live=polite]")
    refute has_element?(view, "#interpret-goal[aria-busy=true]")
    assert has_element?(view, "#goal-text[rows='2']")

    describe_goal(view, "  ")
    assert_push_event(view, "focus", %{to: "#goal-text"})

    describe_goal(view, "Backend work in Elixir and Phoenix")
    assert_receive {:llm_call, :interpret_goal, task_pid}
    assert has_element?(view, "#interpret-goal[aria-busy=true][data-busy-server]")
    refute has_element?(view, "#interpret-goal.opacity-70")

    send(task_pid, :release)
    render_async(view)
    assert has_element?(view, "#interpret-goal[aria-busy=false]")
  end

  test "a template picked while the call runs is not overridden", %{conn: conn} do
    script_llm(self(), %{
      interpret_goal: fn req ->
        receive do
          :release -> Fake.complete(req)
        end
      end
    })

    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    describe_goal(view, "Backend work in Elixir and Phoenix")
    assert_receive {:llm_call, :interpret_goal, task_pid}
    view |> form("#goal-form", %{"goal" => "frontend-developer"}) |> render_change()

    send(task_pid, :release)
    render_async(view)

    assert has_element?(view, "#goal-proposal-option")
    refute has_element?(view, "#goal-proposal-option[checked]")
    assert has_element?(view, "#goal-frontend-developer[checked]")
  end
end
