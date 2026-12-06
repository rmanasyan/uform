defmodule UformWeb.PathLiveTest do
  use UformWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.AccountsFixtures
  alias Uform.Demo
  alias Uform.Paths
  alias Uform.Paths.PathStep
  alias Uform.Profiles
  alias Uform.Repo
  alias UformWeb.{Format, PlanText}

  setup :register_and_log_in_user

  describe "with the demo path" do
    setup %{scope: scope} do
      today = Date.utc_today()
      # the demo has two versions: Alex's plan, and the replan without Docker
      {:ok, _path} = Demo.seed(scope, today)
      %{today: today}
    end

    test "shows ordered steps with the first pending as current", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      {:ok, view, _html} = live(conn, ~p"/path")

      {:ok, progress} = Paths.progress(scope, today)
      [s1, s2, s3 | _] = progress.path.steps

      assert has_element?(view, "#step-#{s3.id}[aria-current=step]")
      refute has_element?(view, "#step-#{s1.id}[aria-current]")
      assert has_element?(view, "#step-#{s1.id} .hero-check-mini")
      assert has_element?(view, "#step-#{s2.id} .hero-check-mini")
      refute has_element?(view, "#step-#{s3.id} .hero-check-mini")

      # the estimate says what's left on a started step, and explains experience
      assert has_element?(view, "#step-#{s3.id}", "left of")
      assert has_element?(view, "#step-#{s3.id}", "−10% for experience")

      linux = Enum.find(progress.path.steps, &(&1.skill_key == "linux"))
      assert has_element?(view, "#step-#{linux.id}", "Recommended for this goal")
      refute has_element?(view, "#step-#{linux.id}", "Goal requires it")

      planned = for step <- progress.path.steps, step.status != :skipped, do: "step-#{step.id}"
      assert step_ids(view) == planned
      assert length(planned) == 10

      assert has_element?(
               view,
               "#path-summary",
               "10 steps, #{Format.duration(progress.remaining_minutes)}, version 2, finishing "
             )
    end

    test "compares paces and switches without a new version", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      {:ok, view, _html} = live(conn, ~p"/path")
      {:ok, progress} = Paths.progress(scope, today)

      for pace <- [:sprint, :steady, :gentle] do
        {:ok, schedule} = progress.paces[pace]

        assert has_element?(
                 view,
                 "#pace-#{pace}",
                 Format.date(schedule.finish_on, today)
               )
      end

      assert has_element?(view, "#pace-steady[aria-pressed=true]")

      view |> element("#pace-sprint") |> render_click()

      assert Profiles.get_profile(scope).pace == :sprint
      assert length(Paths.list_versions(scope)) == 2
      assert has_element?(view, "#pace-sprint[aria-pressed=true]")
      assert has_element?(view, "#flash-info", "Switched to Sprint.")
    end

    test "suggests fixes when over budget", %{conn: conn, scope: scope, today: today} do
      set_deadline(scope, Date.add(today, 130))
      {:ok, view, _html} = live(conn, ~p"/path")

      assert has_element?(view, "#budget", "over by")
      assert has_element?(view, "#suggestions #suggest-pace-sprint", "Switch to Sprint")
      assert has_element?(view, "#suggestions #suggest-drop", "Drop the optional skills")
      assert has_element?(view, "#suggestions #suggest-deadline")
      refute has_element?(view, "#suggest-pace-gentle")

      {:ok, progress} = Paths.progress(scope, today)
      {:ok, steady} = progress.paces.steady

      assert has_element?(
               view,
               "#suggest-deadline",
               "Move the deadline to #{Format.date(steady.finish_on, today)}"
             )

      view |> element("#suggest-deadline") |> render_click()

      assert Profiles.get_profile(scope).deadline == steady.finish_on
      refute has_element?(view, "#budget", "over by")
      refute has_element?(view, "#suggestions")
      assert length(Paths.list_versions(scope)) == 2
    end

    test "switching pace from a suggestion makes the path fit", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      set_deadline(scope, Date.add(today, 130))
      {:ok, view, _html} = live(conn, ~p"/path")

      view |> element("#suggest-pace-sprint") |> render_click()

      assert Profiles.get_profile(scope).pace == :sprint
      refute has_element?(view, "#suggestions")
      refute has_element?(view, "#budget", "over by")
    end

    test "dropping optional skills makes one new version", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      set_deadline(scope, Date.add(today, 130))
      {:ok, view, _html} = live(conn, ~p"/path")

      view |> element("#suggest-drop") |> render_click()

      excluded =
        for goal_skill <- Profiles.get_profile(scope).active_goal.goal_skills,
            goal_skill.excluded,
            do: goal_skill.skill_key

      assert Enum.sort(excluded) == ~w(docker github-actions linux liveview)
      assert Paths.active_path(scope).version == 3
      assert length(Paths.list_versions(scope)) == 3
      assert has_element?(view, "#flash-info", "Path updated to version 3.")
      assert has_element?(view, "#path-summary", "version 3")
    end

    test "a failed drop changes nothing and replans nothing", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      set_deadline(scope, Date.add(today, 130))
      # an optional step whose skill no longer exists (a custom skill removed since)
      liveview = Enum.find(Paths.active_path(scope).steps, &(&1.skill_key == "liveview"))

      Repo.update_all(from(s in PathStep, where: s.id == ^liveview.id),
        set: [skill_key: "u-gone"]
      )

      {:ok, view, _html} = live(conn, ~p"/path")
      view |> element("#suggest-drop") |> render_click()

      assert has_element?(view, "#flash-error", "Nothing was replanned.")

      excluded =
        for gs <- Profiles.get_profile(scope).active_goal.goal_skills,
            gs.excluded,
            do: gs.skill_key

      assert excluded == ["docker"]
      assert length(Paths.list_versions(scope)) == 2
    end

    test "skipping a step moves it to the skipped list", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/path")

      steps = Paths.active_path(scope).steps
      s4 = Enum.at(steps, 3)
      planner_skipped = Enum.find(steps, &(&1.status == :skipped))

      assert has_element?(view, "#skipped #skipped-#{planner_skipped.id}")
      refute has_element?(view, "#skip-#{Enum.at(steps, 0).id}")

      view |> element("#skip-#{s4.id}") |> render_click()

      refute has_element?(view, "#steps #step-#{s4.id}")
      assert has_element?(view, "#skipped #skipped-#{s4.id}", s4.name)
      assert has_element?(view, "#flash-info", "Skipped #{s4.name}.")
      assert Enum.find(Paths.active_path(scope).steps, &(&1.id == s4.id)).status == :skipped
      assert length(Paths.list_versions(scope)) == 2
    end

    test "restoring a step you skipped puts it back in the list", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/path")

      steps = Paths.active_path(scope).steps
      s4 = Enum.at(steps, 3)
      planner_skipped = Enum.find(steps, &(&1.status == :skipped))

      view |> element("#skip-#{s4.id}") |> render_click()
      refute has_element?(view, "#restore-#{planner_skipped.id}")

      view |> element("#restore-#{s4.id}") |> render_click()

      assert has_element?(view, "#steps #step-#{s4.id}")
      refute has_element?(view, "#skipped-#{s4.id}")
      assert has_element?(view, "#flash-info", "Restored #{s4.name}.")
      assert Enum.find(Paths.active_path(scope).steps, &(&1.id == s4.id)).status == :pending
      assert length(Paths.list_versions(scope)) == 2

      render_click(view, "restore_step", %{"id" => planner_skipped.id})
      assert has_element?(view, "#flash-error")
      render_click(view, "restore_step", %{})
      assert has_element?(view, "#skipped-#{planner_skipped.id}")
    end

    test "pace turbo is rejected", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/path")

      render_click(view, "set_pace", %{"option" => "turbo"})

      assert has_element?(view, "#flash-error")
      assert Profiles.get_profile(scope).pace == :steady
      assert has_element?(view, "#pace-steady[aria-pressed=true]")
    end

    test "offers the plan as a calendar and as a checklist", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      tomorrow = Date.add(today, 1)
      iso = Date.to_iso8601(tomorrow)

      {:ok, view, _html} =
        conn |> put_connect_params(%{"today" => iso}) |> live(~p"/path")

      # the time is a LiveView form, never a native submit, which would unload the socket
      assert has_element?(view, "#export #export-calendar[phx-change=set_export_at]")
      assert has_element?(view, "#export-calendar[phx-submit=set_export_at]")
      refute has_element?(view, "#export-calendar[action]")

      assert has_element?(
               view,
               "#export-calendar select[name=at] option[value='08:30'][selected]"
             )

      # both files are download links, which LiveView leaves alone
      ics = ~p"/path/export.ics?#{[at: "08:30", today: iso]}"

      assert has_element?(
               view,
               "#export a#export-ics[download][href='#{ics}']",
               "Download calendar (.ics)"
             )

      assert has_element?(
               view,
               "#export a#export-markdown[download][href='/path/export.md?today=#{iso}']",
               "Download checklist (.md)"
             )

      {:ok, progress} = Paths.progress(scope, tomorrow)

      assert has_element?(
               view,
               "#export-calendar-reading",
               PlanText.calendar_reading(progress, tomorrow)
             )

      assert has_element?(view, "#export-checklist-reading", PlanText.checklist_reading(progress))
    end

    test "picking a time patches the calendar link", %{conn: conn, today: today} do
      iso = today |> Date.add(1) |> Date.to_iso8601()
      {:ok, view, _html} = conn |> put_connect_params(%{"today" => iso}) |> live(~p"/path")

      view |> element("#export-calendar") |> render_change(%{"at" => "19:00"})

      assert has_element?(
               view,
               "#export-ics[href='#{~p"/path/export.ics?#{[at: "19:00", today: iso]}"}']"
             )

      assert has_element?(view, "#export-calendar option[value='19:00'][selected]")

      # a time it doesn't offer, or no time at all, means 08:30
      view |> element("#export-calendar") |> render_submit(%{"at" => "25:99"})

      assert has_element?(
               view,
               "#export-ics[href='#{~p"/path/export.ics?#{[at: "08:30", today: iso]}"}']"
             )

      render_change(view, "set_export_at", %{})
      assert has_element?(view, "#export-calendar option[value='08:30'][selected]")
    end

    test "malformed and foreign events change nothing", %{conn: conn, scope: scope} do
      other = Scope.for_user(AccountsFixtures.user_fixture())
      {:ok, other_path} = Demo.seed(other, Date.utc_today())
      foreign = Enum.find(other_path.steps, &(&1.status == :pending))

      {:ok, view, _html} = live(conn, ~p"/path")

      render_click(view, "skip_step", %{"id" => foreign.id})
      assert has_element?(view, "#flash-error")

      render_click(view, "skip_step", %{})
      render_click(view, "set_pace", %{})
      render_click(view, "extend_deadline", %{})
      render_click(view, "drop_recommended", %{})

      assert Enum.find(Paths.active_path(other).steps, &(&1.id == foreign.id)).status == :pending
      assert Profiles.get_profile(scope).pace == :steady
      assert length(Paths.list_versions(scope)) == 2
      assert has_element?(view, "#steps")
    end
  end

  test "no profile shows the way to the wizard", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/path")

    assert has_element?(view, "#no-profile a[href='/profile']")
    refute has_element?(view, "#steps")
  end

  test "no goal shows the way to pick one", %{conn: conn, scope: scope} do
    profile_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/path")

    assert has_element?(view, "#no-goal a[href='/profile?step=goal']")
    refute has_element?(view, "#steps")
  end

  test "the first render shows a skeleton until the socket connects", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())

    html = conn |> get(~p"/path") |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.query(document, "#path-loading") |> Enum.count() == 1
    assert LazyHTML.query(document, "#steps") |> Enum.empty?()
  end

  defp set_deadline(scope, date) do
    {:ok, _profile} = Profiles.save_profile(scope, %{"deadline" => Date.to_iso8601(date)})
  end

  # The step cards in `#steps`, in document order.
  defp step_ids(view) do
    view
    |> element("#steps")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("article[id^=step-]")
    |> LazyHTML.attribute("id")
  end
end
