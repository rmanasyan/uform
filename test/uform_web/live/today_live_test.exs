defmodule UformWeb.TodayLiveTest do
  use UformWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.AccountsFixtures
  alias Uform.Demo
  alias Uform.Paths
  alias Uform.Paths.{LearningPath, StudySession}
  alias Uform.Profiles
  alias Uform.Repo
  alias UformWeb.{Format, PlanText}

  setup :register_and_log_in_user

  describe "with the demo path" do
    setup %{scope: scope} do
      today = Date.utc_today()
      {:ok, _path} = Demo.seed(scope, today)
      coach_notes_fixture(scope)
      {:ok, progress} = Paths.progress(scope, today)
      [_s1, _s2, s3, s4, s5 | _] = progress.path.steps
      %{today: today, progress: progress, s3: s3, s4: s4, s5: s5}
    end

    test "shows today's step with its actions", %{conn: conn, today: today, s3: s3, s4: s4} do
      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "h1", Format.long_date(today))
      assert has_element?(view, "#session #step-#{s3.id}[aria-current=step]", s3.name)
      assert has_element?(view, "#mark-done", "Mark done")
      assert has_element?(view, "#log-session", "Log 20 min")
      assert has_element?(view, "#skip-step", "Skip, I know it")
      assert has_element?(view, "#missed-yesterday", "I missed yesterday")
      assert has_element?(view, "#next-up", s4.name)
      assert has_element?(view, "#steps-progress[aria-valuenow='2']")
      assert has_element?(view, "#budget")
      assert has_element?(view, "#today-status", "Steady pace")
      refute has_element?(view, "#notice")
    end

    test "mark done shows the next step and the new finish date", %{
      conn: conn,
      scope: scope,
      today: today,
      progress: progress,
      s3: s3,
      s4: s4,
      s5: s5
    } do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#mark-done") |> render_click()

      assert has_element?(view, "#session #step-#{s4.id}", s4.name)
      refute has_element?(view, "#session #step-#{s3.id}")
      assert has_element?(view, "#next-up", s5.name)
      assert has_element?(view, "#notice", "Marked #{s3.name} done.")
      assert has_element?(view, "#notice", "Next: #{s4.name}.")
      assert has_element?(view, "#notice", "Finish")

      {:ok, after_done} = Paths.progress(scope, today)
      assert after_done.done_count == progress.done_count + 1
      assert has_element?(view, "#steps-progress[aria-valuenow='3']")
    end

    test "mark done can be undone from the notice", %{
      conn: conn,
      scope: scope,
      today: today,
      progress: progress,
      s3: s3
    } do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#mark-done") |> render_click()
      assert has_element?(view, "#notice #undo", "Undo")

      view |> element("#undo") |> render_click()

      assert has_element?(view, "#session #step-#{s3.id}[aria-current=step]")
      assert has_element?(view, "#notice", "Undone.")
      refute has_element?(view, "#undo")
      {:ok, now} = Paths.progress(scope, today)
      assert now.done_count == progress.done_count
      assert Enum.find(Paths.active_path(scope).steps, &(&1.id == s3.id)).status == :pending
    end

    test "skip can be undone from the notice", %{conn: conn, scope: scope, s3: s3, s4: s4} do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#skip-step") |> render_click()
      assert has_element?(view, "#session #step-#{s4.id}")

      view |> element("#notice #undo") |> render_click()

      assert has_element?(view, "#session #step-#{s3.id}")
      assert has_element?(view, "#notice", "Undone.")
      assert Enum.find(Paths.active_path(scope).steps, &(&1.id == s3.id)).status == :pending
      # the demo's two versions, and no new one
      assert length(Paths.list_versions(scope)) == 2
    end

    test "log session lowers the remaining time", %{
      conn: conn,
      scope: scope,
      today: today,
      progress: progress,
      s3: s3
    } do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#log-session") |> render_click()

      {:ok, after_log} = Paths.progress(scope, today)
      left = after_log.step_remaining[s3.id]
      assert left == progress.step_remaining[s3.id] - 20

      assert has_element?(view, "#notice", "Logged 20 min on #{s3.name}.")
      assert has_element?(view, "#notice", "#{Format.duration(left)} left on this step.")
      assert has_element?(view, "#session #step-#{s3.id}")

      logged_today =
        Repo.aggregate(
          from(s in StudySession, where: s.step_id == ^s3.id and s.on_date == ^today),
          :count
        )

      assert logged_today == 1
    end

    test "skip moves on", %{conn: conn, scope: scope, s3: s3, s4: s4} do
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#skip-step") |> render_click()

      assert has_element?(view, "#session #step-#{s4.id}")
      refute has_element?(view, "#session #step-#{s3.id}")
      assert has_element?(view, "#notice", "Skipped #{s3.name}. Next: #{s4.name}.")
      assert Enum.find(Paths.active_path(scope).steps, &(&1.id == s3.id)).status == :skipped
      # the demo's two versions, and no new one
      assert length(Paths.list_versions(scope)) == 2
    end

    test "another user's step id is rejected", %{
      conn: conn,
      scope: scope,
      today: today,
      progress: progress,
      s3: s3
    } do
      other = Scope.for_user(AccountsFixtures.user_fixture())
      {:ok, other_path} = Demo.seed(other, today)
      foreign = Enum.find(other_path.steps, &(&1.status == :pending))
      {:ok, other_before} = Paths.progress(other, today)

      {:ok, view, _html} = live(conn, ~p"/today")

      render_click(view, "done", %{"id" => foreign.id})
      assert has_element?(view, "#flash-error")

      render_click(view, "skip", %{"id" => foreign.id})
      render_click(view, "log", %{"id" => foreign.id})
      render_click(view, "done", %{})
      render_click(view, "log", %{"id" => "not-a-uuid"})

      assert Enum.find(Paths.active_path(other).steps, &(&1.id == foreign.id)).status == :pending
      {:ok, other_after} = Paths.progress(other, today)
      assert other_after.step_remaining == other_before.step_remaining

      {:ok, unchanged} = Paths.progress(scope, today)
      assert unchanged.done_count == progress.done_count
      assert unchanged.step_remaining == progress.step_remaining
      assert has_element?(view, "#session #step-#{s3.id}")
      refute has_element?(view, "#notice")
    end

    test "path complete", %{conn: conn, scope: scope, s3: s3} do
      {:ok, view, _html} = live(conn, ~p"/today")
      assert has_element?(view, "#session #step-#{s3.id}")

      for step <- Paths.active_path(scope).steps, step.status == :pending do
        {:ok, _step} = Paths.complete_step(scope, step.id)
      end

      assert has_element?(view, "#path-complete", "Path complete")
      assert has_element?(view, "#path-complete a[href='/progress']")
      refute has_element?(view, "#session")
    end

    test "non-study day names the next session", %{conn: conn, scope: scope, today: today} do
      tomorrow = Date.add(today, 1)
      save_profile(scope, %{"study_days" => [Date.day_of_week(tomorrow)]})

      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#session-when", "Next session #{Format.date(tomorrow, today)}")
    end

    test "a study day names today's minutes", %{conn: conn, scope: scope, today: today} do
      save_profile(scope, %{"study_days" => [Date.day_of_week(today)]})

      {:ok, view, _html} = live(conn, ~p"/today")

      assert has_element?(view, "#session-when", "Today: ")
    end

    test "the session line counts what you logged today", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      save_profile(scope, %{"study_days" => [Date.day_of_week(today)]})
      {:ok, view, _html} = live(conn, ~p"/today")

      view |> element("#log-session") |> render_click()

      {:ok, progress} = Paths.progress(scope, today)
      assert progress.logged_today == 20
      {:ok, schedule} = progress.paces.steady
      {:today, planned} = PlanText.today_session(schedule, today)
      total = min(schedule.daily_minutes, planned + 20)

      assert has_element?(
               view,
               "#session-when",
               "Today: #{Format.duration(total - 20)} left of #{Format.duration(total)}"
             )
    end

    test "the session line says when today's minutes are done", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      save_profile(scope, %{"study_days" => [Date.day_of_week(today)], "weekly_minutes" => 20})
      {:ok, view, _html} = live(conn, ~p"/today")
      assert has_element?(view, "#session-when", "Today: 20 min")

      view |> element("#log-session") |> render_click()

      assert has_element?(view, "#session-when", "Today's 20 min is done")
    end

    test "over budget shows in the header and the missed notice", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      save_profile(scope, %{"deadline" => Date.to_iso8601(Date.add(today, 130))})

      {:ok, view, _html} = live(conn, ~p"/today")
      assert has_element?(view, "#today-status", "Steady pace, over by")
      assert has_element?(view, "#fix-budget[href='/path#suggestions']", "Get back on schedule")

      view |> element("#missed-yesterday") |> render_click()

      assert has_element?(
               view,
               "#notice",
               "Marked yesterday as missed. The plan starts again from today: finishing"
             )

      assert has_element?(view, "#notice", "over by")
      refute has_element?(view, "#notice", "than planned")
    end
  end

  test "I missed yesterday reschedules from today", %{conn: conn, scope: scope} do
    today = Date.utc_today()
    yesterday = Date.add(today, -1)
    profile_fixture(scope, %{"deadline" => Date.to_iso8601(Date.add(today, 3650))})
    goal_fixture(scope)
    {:ok, _path} = Paths.generate(scope, today)
    coach_notes_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/today")
    refute has_element?(view, "#missed-week")

    refute has_element?(view, "#fix-budget")
    view |> element("#missed-yesterday") |> render_click()

    {:ok, progress} = Paths.progress(scope, today)
    finish_on = Format.date(PlanText.finish_on(progress), today)

    assert has_element?(
             view,
             "#notice",
             "Marked yesterday as missed. The plan starts again from today: " <>
               "finishing #{finish_on}, still within budget."
           )

    assert missed_days(scope) == [yesterday]

    # `missed_this_week` counts the ISO week of today, which on a Monday
    # does not hold yesterday.
    same_week? = Date.beginning_of_week(yesterday) == Date.beginning_of_week(today)
    {:ok, progress} = Paths.progress(scope, today)
    assert progress.missed_this_week == if(same_week?, do: 1, else: 0)
    assert has_element?(view, "#missed-week") == same_week?

    # Idempotent: a second click records nothing new.
    view |> element("#missed-yesterday") |> render_click()
    assert missed_days(scope) == [yesterday]
  end

  test "the account menu moves focus in when it opens and closes on Escape", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#account-menu[phx-key=escape][phx-window-keydown]")
    assert has_element?(view, "#account-menu-button[phx-click*=focus_first]")
  end

  test "without a deadline the missed notice leaves the budget out", %{conn: conn, scope: scope} do
    today = Date.utc_today()
    path_fixture(scope, today)
    coach_notes_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#missed-yesterday") |> render_click()

    {:ok, progress} = Paths.progress(scope, today)
    finish_on = Format.date(PlanText.finish_on(progress), today)

    assert has_element?(
             view,
             "#notice",
             "Marked yesterday as missed. The plan starts again from today: finishing #{finish_on}."
           )

    refute has_element?(view, "#notice", "budget")
    refute has_element?(view, "#notice", "over by")
  end

  describe "today comes from the browser" do
    setup %{scope: scope} do
      path_fixture(scope, Date.utc_today())
      coach_notes_fixture(scope)
      :ok
    end

    test "the connect param sets the date the screen plans from", %{conn: conn, scope: scope} do
      tomorrow = Date.add(Date.utc_today(), 1)

      {:ok, view, _html} =
        conn
        |> put_connect_params(%{"today" => Date.to_iso8601(tomorrow)})
        |> live(~p"/today")

      assert has_element?(view, "h1", Format.long_date(tomorrow))

      # "I missed yesterday" means the browser's yesterday
      view |> element("#missed-yesterday") |> render_click()
      assert missed_days(scope) == [Date.utc_today()]
    end

    test "a date far from UTC falls back to the UTC date", %{conn: conn} do
      far = Date.add(Date.utc_today(), 5)

      {:ok, view, _html} =
        conn
        |> put_connect_params(%{"today" => Date.to_iso8601(far)})
        |> live(~p"/today")

      assert has_element?(view, "h1", Format.long_date(Date.utc_today()))
      refute has_element?(view, "h1", Format.long_date(far))
    end
  end

  describe "a notice and a change made elsewhere" do
    setup %{scope: scope} do
      today = Date.utc_today()
      path_fixture(scope, today)
      coach_notes_fixture(scope)
      %{today: today}
    end

    # A replan makes a new version with new steps: the notice's Next and
    # finish describe the old one, and its Undo could no longer find the step.
    test "a replan in another tab takes the notice and its Undo away", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      {:ok, view, _html} = live(conn, ~p"/today")
      view |> element("#mark-done") |> render_click()
      assert has_element?(view, "#notice #undo")

      {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
      {:ok, %{version: 2}} = Paths.generate(scope, today)
      coach_notes_fixture(scope)
      _ = render(view)

      refute has_element?(view, "#notice")
      refute has_element?(view, "#undo")
      assert_push_event(view, "focus", %{to: "#mark-done", if_lost: true})
    end

    test "a change on the same version keeps the notice", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      {:ok, view, _html} = live(conn, ~p"/today")
      view |> element("#mark-done") |> render_click()

      {:ok, progress} = Paths.progress(scope, today)
      {:ok, _} = Paths.log_session(scope, progress.next_step.id, 5, today)
      _ = render(view)

      assert has_element?(view, "#notice #undo")
    end
  end

  test "no profile shows the way to the wizard", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#no-profile a[href='/profile']")
    refute has_element?(view, "#session")
  end

  test "no goal shows the way to pick one", %{conn: conn, scope: scope} do
    profile_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/today")

    assert has_element?(view, "#no-goal a[href='/profile?step=goal']")
    refute has_element?(view, "#session")
  end

  test "the first render shows a skeleton until the socket connects", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)

    html = conn |> get(~p"/today") |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.query(document, "#today-loading") |> Enum.count() == 1
    assert LazyHTML.query(document, "#session") |> Enum.empty?()

    # the UTC date never shows before the browser's local date arrives
    refute LazyHTML.query(document, "h1") |> LazyHTML.text() =~ Format.long_date(Date.utc_today())
  end

  test "the skeleton draws the session card's loading shape, Log at its foot", %{
    conn: conn,
    scope: scope
  } do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)

    document = conn |> get(~p"/today") |> html_response(200) |> LazyHTML.from_document()

    assert LazyHTML.query(document, "#today-loading-card") |> Enum.count() == 1

    assert LazyHTML.query(document, "#today-loading-card .max-sm\\:h-11.h-10") |> Enum.count() >=
             4

    assert LazyHTML.query(document, "#today-loading-card-body-log") |> Enum.count() == 1

    assert LazyHTML.query(document, "#today-loading-card #today-loading-card-body-log .w-28")
           |> Enum.count() == 1
  end

  defp save_profile(scope, attrs) do
    {:ok, _profile} = Profiles.save_profile(scope, attrs)
  end

  defp missed_days(scope) do
    profile_id = Paths.active_path(scope).profile_id

    Repo.all(
      from s in StudySession,
        join: p in LearningPath,
        on: p.id == s.path_id,
        where: p.profile_id == ^profile_id and s.status == :missed,
        select: s.on_date
    )
  end
end
