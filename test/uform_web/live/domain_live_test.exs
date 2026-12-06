defmodule UformWeb.DomainLiveTest do
  @moduledoc """
  The domain page (D14): the coach drafts a skill map for a field outside
  software, or the learner builds one by hand when the AI fails; they edit
  it, see it planned on their own week, and make it their goal.
  """
  use UformWeb.ConnCase, async: true

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Coach.{DomainDraft, Result}
  alias Uform.LLM.Fake
  alias Uform.{Paths, Profiles}
  alias Uform.Skills.{Catalog, Pack}
  alias UformWeb.{CoachText, Format}

  @topic "underwater photography"

  setup :register_and_log_in_user

  defp draft(view, topic) do
    view |> form("#topic-form", %{"topic" => topic}) |> render_submit()
  end

  # The fixture's draft, as the coach turns it into a pack.
  defp fixture_pack do
    {:ok, pack} = DomainDraft.parse(response(:draft_domain_pack).json, @topic)
    pack
  end

  # A draft call that waits for `:go`, so the test sees it loading.
  defp script_waiting_draft do
    script_llm(self(), %{
      draft_domain_pack: fn request ->
        receive do
          :go -> Fake.complete(request)
        end
      end
    })
  end

  defp drafted_view(conn) do
    script_waiting_draft()
    {:ok, view, _html} = live(conn, ~p"/domain")
    draft(view, @topic)
    assert_receive {:llm_call, :draft_domain_pack, pid}
    send(pid, :go)
    render_async(view, 1000)
    view
  end

  describe "with a profile" do
    setup %{scope: scope} do
      profile_fixture(scope)
      :ok
    end

    test "drafting shows the coach's map, planned on the learner's week", %{
      conn: conn,
      scope: scope
    } do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")
      assert has_element?(view, "#topic-form button[type=submit]", "Draft a skill map")
      refute has_element?(view, "#cancel-draft")

      draft(view, @topic)
      assert_receive {:llm_call, :draft_domain_pack, pid}
      assert has_element?(view, "#draft-loading #draft-badge[data-status=loading]")
      assert has_element?(view, "#draft-loading", "Drafting takes up to a minute")
      refute has_element?(view, "#pack-form")

      send(pid, :go)
      render_async(view, 1000)

      assert has_element?(view, "#draft-badge[data-status=ai]")
      refute has_element?(view, "#draft-loading")
      assert has_element?(view, "#pack-skill-0-name[value='Dive certification']")
      assert has_element?(view, "#pack-skill-9-name[value='Colour correction in post']")
      refute has_element?(view, "#pack-skill-10")
      assert has_element?(view, "#pack-skill-1-requires", "Dive certification")
      assert has_element?(view, "#pack-skill-1-level option[selected][value='3']", "proficient")

      today = Date.utc_today()
      {:ok, outcome} = Profiles.preview_pack(scope, fixture_pack(), today)
      {:ok, schedule} = outcome.paces.steady

      assert has_element?(view, "#pack-preview #pack-graph-node-u-buoyancy-control")
      assert has_element?(view, "#pack-finish", Format.date(schedule.finish_on, today))
      assert has_element?(view, "#pack-total", Format.duration(outcome.plan.total_minutes))
      # the steps in the plan's order, which isn't the map's
      [first | _] = outcome.plan.steps
      assert first.name != "Dive certification"
      assert has_element?(view, "#pack-steps li:first-child", first.name)
      assert has_element?(view, "#pack-steps li", "Dive certification")
      refute has_element?(view, "#pack-errors")
    end

    test "removing a row updates the preview", %{conn: conn} do
      view = drafted_view(conn)
      total = view |> element("#pack-total") |> render()

      view |> form("#pack-form") |> render_change(%{"pack" => %{"skills_drop" => ["", "0"]}})

      refute has_element?(view, "#pack-skill-9")
      refute has_element?(view, "input[value='Dive certification']")
      refute has_element?(view, "#pack-graph-node-u-dive-certification")
      refute has_element?(view, "#pack-steps li", "Dive certification")
      assert has_element?(view, "#pack-graph-node-u-buoyancy-control")
      # buoyancy control built on the dropped row, and no longer does
      refute has_element?(view, "#pack-skill-0-requires")
      assert view |> element("#pack-total") |> render() != total
    end

    test "renaming a row to another's name says so and holds the last plan, dimmed", %{
      conn: conn
    } do
      view = drafted_view(conn)
      finish = view |> element("#pack-finish") |> render()

      view
      |> form("#pack-form", %{
        "pack" => %{"skills" => %{"1" => %{"name" => "Dive certification"}}}
      })
      |> render_change()

      assert has_element?(
               view,
               "#pack-skill-1",
               "Dive certification is already in this map. Rename or remove one."
             )

      assert has_element?(view, "#pack-skill-1-name[aria-invalid=true]")
      assert has_element?(view, "#pack-skill-1-name[aria-describedby=pack-skill-1-name-error-0]")
      assert has_element?(view, "#pack-skill-1-name-error-0")
      # the last valid plan stays, dimmed, and says what it waits on
      assert has_element?(view, "#pack-preview [data-stale=true] #pack-graph")
      assert view |> element("#pack-finish") |> render() == finish
      assert has_element?(view, "#pack-preview-stale", "Fix what's marked above")
      refute has_element?(view, "#pack-preview-waiting")
    end

    test "adding a row gives a blank one and keeps the plan until it is filled in", %{
      conn: conn
    } do
      view = drafted_view(conn)
      finish = view |> element("#pack-finish") |> render()
      sort = Enum.map(0..9, &to_string/1) ++ ["new"]

      view |> form("#pack-form") |> render_change(%{"pack" => %{"skills_sort" => sort}})

      assert has_element?(view, "#pack-skill-10-name")
      refute has_element?(view, "#pack-skill-10-name[value]")
      # its name takes focus, the whole row scrolled clear of the phone's bar
      assert_push_event(view, "focus", %{to: "#pack-skill-10-name", reveal: "#pack-skill-10"})
      assert view |> element("#pack-finish") |> render() == finish
      assert has_element?(view, "#pack-preview-stale", "Waiting on the new skill")
      # dimmed no further than 90%, so the muted labels and units keep AA contrast
      assert has_element?(view, "#pack-preview [data-stale=true].opacity-90")
      assert has_element?(view, "#pack-summary-bar p.opacity-90")
    end

    test "a blank topic shows the inline error, and no call is made", %{conn: conn} do
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, "   ")

      assert has_element?(view, "#topic[aria-invalid=true]")
      assert has_element?(view, "#topic-form", "Name the field you want to learn")
      refute has_element?(view, "#draft-loading")
      refute_received {:llm_call, _kind, _pid}
    end

    test "when the AI times out, one blank row is there to build the map by hand", %{conn: conn} do
      script_llm(self(), %{draft_domain_pack: fn _request -> error(:timeout) end})
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, "pottery")
      render_async(view, 1000)

      assert has_element?(view, "#draft-badge[data-status=fallback]", "No AI draft")
      assert has_element?(view, "#draft-badge", "AI took too long")
      assert render(view) =~ "Draft again, or add the skills yourself."
      assert has_element?(view, "#pack-skill-0-name")
      refute has_element?(view, "#pack-skill-1")
      refute has_element?(view, "#pack-graph")
      # the blank row waits to be filled in: nothing is marked wrong yet
      refute has_element?(view, "#pack-skill-0 [aria-invalid]")
      assert has_element?(view, "#pack-preview-waiting")

      view
      |> form("#pack-form", %{
        "pack" => %{
          "skills" => %{"0" => %{"name" => "Wedging clay", "level" => "1", "hours" => "2"}}
        }
      })
      |> render_change()

      # a map with no prerequisites draws no graph: the steps say it all
      refute has_element?(view, "#pack-graph")
      assert has_element?(view, "#pack-step-u-wedging-clay", "Wedging clay")
      assert has_element?(view, "#pack-step-u-wedging-clay", "2 h")
      assert has_element?(view, "#pack-summary-bar", "2 h")
    end

    test "a change to the profile re-plans the preview", %{conn: conn, scope: scope} do
      view = drafted_view(conn)
      assert has_element?(view, "#pack-finish", "Steady pace")

      profile_fixture(scope, %{"pace" => "gentle"})

      assert has_element?(view, "#pack-finish", "Gentle pace")
    end

    test "a map's estimates are the plan's, without the developer's experience", %{
      conn: conn
    } do
      view = drafted_view(conn)

      # 16 h asked for at working level, planned as 16 h: no "−10% for experience"
      assert has_element?(view, "#pack-graph-node-u-dive-certification", "16 h")
      assert has_element?(view, "#pack-step-u-dive-certification", "16 h")
      refute render(view) =~ "for experience"
      # the long name takes two lines in its box
      node = "#pack-graph-node-u-marine-life-and-reef-etiquette"
      assert has_element?(view, "#{node} text", "Marine life and reef")
      assert has_element?(view, "#{node} text", "etiquette")
      # below sm, the figures sit pinned under the editor
      assert has_element?(view, "#pack-summary-bar.sticky", "of study")
      assert has_element?(view, "#pack-summary-bar a[href='#pack-preview']")
    end

    test "typing in a row keeps its id, origin and edges", %{conn: conn} do
      view = drafted_view(conn)
      total = view |> element("#pack-total") |> render()

      view
      |> form("#pack-form", %{"pack" => %{"skills" => %{"1" => %{"name" => "Buoyancy and trim"}}}})
      |> render_change()

      # the rows that build on it now name it, and the graph keeps the edges
      assert has_element?(view, "#pack-skill-7-requires", "Buoyancy and trim")
      assert has_element?(view, "#pack-skill-8-requires", "Buoyancy and trim")
      assert has_element?(view, "#pack-graph-edge-u-buoyancy-and-trim-u-wide-angle-composition")
      assert has_element?(view, "#pack-graph-edge-u-dive-certification-u-buoyancy-and-trim")
      assert has_element?(view, "#pack-skill-1 input[name='pack[skills][1][origin]'][value=ai]")

      assert has_element?(
               view,
               "#pack-skill-1 input[name='pack[skills][1][id]'][value=buoyancy-control]"
             )

      assert view |> element("#pack-total") |> render() == total
      refute has_element?(view, "#pack-preview-stale")
    end

    test "a crafted row of the wrong shape renders as empty, never a crash", %{conn: conn} do
      view = drafted_view(conn)

      render_change(view, "validate", %{
        "pack" => %{
          "skills_sort" => ["0"],
          "skills_drop" => [""],
          "skills" => %{
            "0" => %{
              "name" => "Fins",
              "level" => %{"a" => "b"},
              "hours" => ["6"],
              "requires" => "dive-certification",
              "id" => %{"x" => "1"},
              "origin" => ["ai"]
            }
          }
        }
      })

      assert has_element?(view, "#pack-skill-0-name[value=Fins]")
      refute has_element?(view, "#pack-skill-0-requires")
      refute has_element?(view, "#pack-skill-0 input[name='pack[skills][0][requires][]']")
      assert has_element?(view, "#pack-skill-0", "Pick a level.")
      assert has_element?(view, "#pack-skill-0", "Enter whole hours, like 8.")
    end

    test "each row control has one label, and the badge isn't inside a live region", %{
      conn: conn
    } do
      view = drafted_view(conn)
      doc = view |> render() |> LazyHTML.from_fragment()

      for control <- ~w(name level hours) do
        labels = LazyHTML.query(doc, "label[for='pack-skill-0-#{control}']")
        assert Enum.count(labels) == 1
        assert LazyHTML.query(doc, "label:has(#pack-skill-0-#{control})") |> Enum.count() == 0
      end

      refute has_element?(view, "[aria-live] #draft-badge")

      assert has_element?(
               view,
               "#draft-announce[role=status]",
               "Skill map drafted, with 10 skills."
             )
    end

    test "once a map exists, drafting again asks first and keeps it until confirmed", %{
      conn: conn
    } do
      view = drafted_view(conn)
      assert has_element?(view, "#draft-pack", "Draft again")
      refute has_element?(view, "#draft-pack", "Draft a skill map")

      view
      |> form("#pack-form", %{"pack" => %{"skills" => %{"0" => %{"hours" => "12"}}}})
      |> render_change()

      draft(view, "underwater photography")

      assert has_element?(view, "#confirm-redraft", "Replace your edited map?")
      refute_receive {:llm_call, :draft_domain_pack, _pid}, 100
      assert has_element?(view, "#pack-skill-0-hours[value='12']")

      # keeping the map closes the sheet and changes nothing
      render_click(view, "keep_map", %{})
      refute has_element?(view, "#confirm-redraft")
      assert has_element?(view, "#pack-skill-0-hours[value='12']")

      draft(view, "underwater photography")
      view |> element("#confirm-redraft-button") |> render_click()

      assert_receive {:llm_call, :draft_domain_pack, pid}
      refute_receive {:llm_call, :draft_domain_pack, _pid}, 100
      assert has_element?(view, "#draft-loading")
      refute has_element?(view, "#confirm-redraft")

      send(pid, :go)
      render_async(view, 1000)
      assert has_element?(view, "#pack-skill-0-hours[value='16']")
    end

    test "while drafting, the seconds count up and the topic is read-only", %{conn: conn} do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, @topic)
      assert_receive {:llm_call, :draft_domain_pack, pid}

      assert has_element?(view, "#topic[readonly]")
      assert has_element?(view, "#draft-elapsed", "0 s")
      assert has_element?(view, "#draft-announce", "Drafting your skill map.")

      send(view.pid, :draft_tick)
      send(view.pid, :draft_tick)
      assert has_element?(view, "#draft-elapsed", "2 s")
      refute has_element?(view, "[aria-live] #draft-elapsed")
      refute has_element?(view, "[role=status] #draft-elapsed")

      send(pid, :go)
      render_async(view, 1000)
      refute has_element?(view, "#draft-elapsed")
      refute has_element?(view, "#topic[readonly]")
      # a tick after the answer changes nothing
      send(view.pid, :draft_tick)
      assert has_element?(view, "#draft-badge[data-status=ai]")
    end

    test "cancel brings back the map that was there and makes no more calls", %{conn: conn} do
      view = drafted_view(conn)

      view
      |> form("#pack-form", %{"pack" => %{"skills" => %{"0" => %{"hours" => "12"}}}})
      |> render_change()

      draft(view, "underwater photography")
      view |> element("#confirm-redraft-button") |> render_click()
      assert_receive {:llm_call, :draft_domain_pack, pid}

      view |> element("#cancel-draft") |> render_click()

      refute has_element?(view, "#draft-loading")
      refute has_element?(view, "#cancel-draft")
      assert has_element?(view, "#draft-badge[data-status=ai]")
      assert has_element?(view, "#pack-skill-0-hours[value='12']")
      assert has_element?(view, "#pack-preview #pack-graph")
      assert has_element?(view, "#draft-announce", "Drafting cancelled.")

      # the cancelled call finishing late changes nothing
      ref = Process.monitor(pid)
      send(pid, :go)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
      refute_receive {:llm_call, :draft_domain_pack, _pid}, 100
      assert has_element?(view, "#pack-skill-0-hours[value='12']")
    end

    test "cancelling the first draft goes back to the topic form", %{conn: conn} do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, @topic)
      assert_receive {:llm_call, :draft_domain_pack, pid}
      view |> element("#cancel-draft") |> render_click()

      refute has_element?(view, "#draft-loading")
      refute has_element?(view, "#pack-form")
      assert has_element?(view, "#draft-pack", "Draft a skill map")
      refute has_element?(view, "#topic[readonly]")

      ref = Process.monitor(pid)
      send(pid, :go)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
    end

    test "a call that crashes still leaves a map to build by hand", %{conn: conn} do
      script_llm(self(), %{draft_domain_pack: fn _request -> raise "boom" end})
      {:ok, view, _html} = live(conn, ~p"/domain")

      capture_log(fn ->
        draft(view, "pottery")
        render_async(view, 1000)
      end)

      assert has_element?(view, "#draft-badge[data-status=fallback]", "No AI draft")
      assert has_element?(view, "#draft-badge", "AI is unavailable")
      assert has_element?(view, "#pack-skill-0-name")
      refute has_element?(view, "#pack-skill-1")
      # the page lives on: the form still answers
      assert has_element?(view, "#draft-pack", "Draft again")
    end

    # The facade catches a crash in the call itself (above), so the page's
    # {:exit, _} clause only runs when the draft task dies, a bug in the
    # coach; nothing a script can do reaches it, so the callback is called.
    test "a draft task that dies still leaves a map to build by hand", %{scope: scope} do
      socket = %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, current_scope: scope, today: Date.utc_today(), flash: %{}}
      }

      {:ok, socket} = UformWeb.DomainLive.mount(%{}, %{}, socket)

      socket =
        Phoenix.Component.assign(socket, status: :ready, draft: :loading, draft_topic: "pottery")

      assert {:noreply, socket} = UformWeb.DomainLive.handle_async(:draft, {:exit, :boom}, socket)

      assert %Result{status: :fallback, reason: :unavailable, value: %Pack{} = pack} =
               socket.assigns.draft

      assert %Pack{title: "pottery", skills: [_blank]} = pack
      assert socket.assigns.pack_form
      assert CoachText.reason(:unavailable) == "AI is unavailable"
    end

    test "pressing Draft twice makes one call", %{conn: conn} do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, @topic)
      draft(view, @topic)

      assert_receive {:llm_call, :draft_domain_pack, pid}
      refute_receive {:llm_call, :draft_domain_pack, _pid}, 100

      send(pid, :go)
      render_async(view, 1000)
      assert has_element?(view, "#draft-badge[data-status=ai]")
    end
  end

  describe "making it my goal" do
    setup %{scope: scope} do
      profile_fixture(scope)
      :ok
    end

    test "saves the map as the goal, plans it and lands on Path", %{conn: conn, scope: scope} do
      today = Date.utc_today()
      goal_fixture(scope)
      {:ok, software} = Paths.generate(scope, today)
      # a done software step stays with the software path
      done = Enum.find(software.steps, &(&1.status == :pending))
      {:ok, _} = Paths.complete_step(scope, done.id)

      view = drafted_view(conn)
      # one primary: the topic's button went secondary when the map came
      assert has_element?(view, "#adopt-pack.bg-primary:not([disabled])", "Make it my goal")
      refute has_element?(view, "#draft-pack.bg-primary")

      assert has_element?(
               view,
               "#adopt-hint",
               "Replaces your current goal, Elixir Backend Developer,"
             )

      {:ok, path, _html} =
        view |> element("#adopt-pack") |> render_click() |> follow_redirect(conn, ~p"/path")

      assert has_element?(path, "#flash-info", "Made it your goal")

      assert %{source: :pack, title: "Underwater photography"} =
               Profiles.get_profile(scope).active_goal

      # the map's first step leads, planned as the preview planned it
      {:ok, outcome} = Profiles.preview_pack(scope, fixture_pack(), today)
      [first | _] = outcome.plan.steps
      assert has_element?(path, "#steps > li:first-child", first.name)
      refute has_element?(path, "#steps", done.name)
      refute has_element?(path, "#steps-experience")
      steps = Paths.active_path(scope).steps

      assert Enum.all?(
               steps,
               &(String.starts_with?(&1.skill_key, "u-") and &1.status == :pending)
             )

      assert Enum.all?(steps, &(&1.experience_factor == 1.0))

      replan_coach_fixture(scope)
      {:ok, progress, _html} = live(conn, ~p"/progress")
      assert has_element?(progress, "#version-2", first.name)
      assert has_element?(progress, "#version-1")
    end

    test "waits for a map without errors, and says why", %{conn: conn, scope: scope} do
      view = drafted_view(conn)

      view
      |> form("#pack-form", %{
        "pack" => %{"skills" => %{"1" => %{"name" => "Dive certification"}}}
      })
      |> render_change()

      assert has_element?(view, "#adopt-pack[disabled]")
      assert has_element?(view, "#adopt-hint", "Fix what's marked above first.")

      # a press that gets through anyway saves nothing and keeps the map
      render_click(view, "adopt_pack", %{})

      assert Profiles.get_profile(scope).active_goal == nil
      assert Profiles.list_custom_skills(scope) == []
      assert has_element?(view, "#pack-skill-1-name[value='Dive certification']")
    end

    test "a map built by hand can be made the goal once every skill is filled in", %{
      conn: conn,
      scope: scope
    } do
      script_llm(self(), %{draft_domain_pack: fn _request -> error(:timeout) end})
      {:ok, view, _html} = live(conn, ~p"/domain")
      draft(view, "pottery")
      render_async(view, 1000)

      assert has_element?(view, "#adopt-pack[disabled]")
      assert has_element?(view, "#adopt-hint", "Give every skill a name and hours first.")

      view
      |> form("#pack-form", %{
        "pack" => %{
          "skills" => %{"0" => %{"name" => "Wedging clay", "level" => "1", "hours" => "2"}}
        }
      })
      |> render_change()

      assert {:error, {:live_redirect, %{to: "/path"}}} =
               view |> element("#adopt-pack:not([disabled])") |> render_click()

      assert %{source: :pack, title: "pottery"} = Profiles.get_profile(scope).active_goal
      assert [%{key: "u-wedging-clay", origin: :user}] = Profiles.list_custom_skills(scope)
      assert Paths.active_path(scope).version == 1
    end

    test "Profile's goal step links here, and keeps a skill map goal unpicked", %{
      conn: conn,
      scope: scope
    } do
      # a map titled like a template is still the map, not the template
      {:ok, template} = Catalog.goal_template(Catalog.dev(), "frontend-developer")

      pack = %Pack{
        title: template.title,
        skills: [%Pack.Skill{id: "row-1", name: "Wedging clay", level: 1, hours: 2}]
      }

      {:ok, _goal} = Profiles.adopt_pack(scope, pack)
      {:ok, _path} = Paths.generate(scope, Date.utc_today())

      {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

      assert has_element?(view, "#plan-another-field[href='/domain']", "Draft a skill map")
      assert has_element?(view, "#current-goal", template.title)
      refute has_element?(view, "#goal-form input[type=radio][checked]")
      # nothing unsaved: the map stays the goal
      assert has_element?(view, "#save-goal[disabled]")
      # the describe box holds to the skill map's topic width
      assert has_element?(view, "#describe-goal-form.max-w-xl")
    end

    test "once the goal is a skill map, the page says so, under Profile's tab", %{
      conn: conn,
      scope: scope
    } do
      goal_fixture(scope)
      {:ok, view, _html} = live(conn, ~p"/domain")
      refute has_element?(view, "#current-map")
      assert has_element?(view, "nav a[href='/profile'][aria-current=page]")

      pack = %Pack{
        title: "Sourdough baking",
        skills: [%Pack.Skill{id: "row-1", name: "Shaping a loaf", level: 1, hours: 2}]
      }

      {:ok, _goal} = Profiles.adopt_pack(scope, pack)
      {:ok, view, _html} = live(conn, ~p"/domain")

      assert has_element?(view, "#current-map", "Your goal is the skill map Sourdough baking.")
      assert has_element?(view, "#current-map-path[href='/path']", "See your path")
      assert has_element?(view, "#topic-form")
    end
  end

  test "without a profile, the page sends the learner to set one up", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/domain")

    assert has_element?(view, "#no-profile a[href='/profile']")
    refute has_element?(view, "#topic-form")

    # and the wizard's goal step doesn't offer a map it can't plan yet
    {:ok, profile, _html} = live(conn, ~p"/profile?step=goal")
    refute has_element?(profile, "#plan-another-field")
  end
end
