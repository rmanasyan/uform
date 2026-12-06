defmodule UformWeb.M3FlowsTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Accounts
  alias Uform.Accounts.Scope
  alias Uform.Paths

  describe "fresh user" do
    setup :register_and_log_in_user

    test "fresh user: wizard to first done step", %{conn: conn, scope: scope} do
      # C1: the wizard builds the profile, goal and first path.
      {:ok, view, _html} = live(conn, ~p"/profile")

      view |> form("#skill-search-form", %{"q" => "react"}) |> render_change()
      view |> element("#add-skill-reactjs") |> render_click()
      view |> form("#skills-form") |> render_submit()
      assert_patch(view, ~p"/profile?step=goal")

      view |> form("#goal-form", %{"goal" => "elixir-backend-developer"}) |> render_change()
      view |> form("#goal-form") |> render_submit()
      assert_patch(view, ~p"/profile?step=availability")

      assert {:error, {:live_redirect, %{to: "/path"}}} =
               view
               |> form("#availability-form", %{
                 "profile" => %{
                   "study_days" => ["1", "3", "5"],
                   "weekly_minutes" => "300",
                   "pace" => "steady"
                 }
               })
               |> render_submit()

      # C2: gaps, then removing a goal skill replans.
      {:ok, gaps, _html} = live(conn, ~p"/gaps")
      assert has_element?(gaps, "#gap-docker")
      gaps |> element("#remove-docker") |> render_click()
      assert has_element?(gaps, "#removed-docker")
      assert Paths.active_path(scope).version == 2

      # C3: the path lists steps, without the removed one.
      {:ok, path, _html} = live(conn, ~p"/path")
      assert has_element?(path, "#steps")
      assert has_element?(path, "#steps li")
      refute Enum.any?(Paths.active_path(scope).steps, &(&1.skill_key == "docker"))
      assert has_element?(path, "#steps article h3", ~r/^\s*Elixir\s*$/)
      refute has_element?(path, "#steps article h3", ~r/^\s*Docker\s*$/)

      # C4: today's session, mark it done. The notes are stored, so no call is made.
      coach_notes_fixture(scope)
      {:ok, today, _html} = live(conn, ~p"/today")
      assert has_element?(today, "#session")
      today |> element("#mark-done") |> render_click()
      assert has_element?(today, "#notice")
      assert Paths.progress(scope, Date.utc_today()) |> elem(1) |> Map.fetch!(:done_count) == 1

      # C4: progress shows the replan and the done step.
      {:ok, progress, _html} = live(conn, ~p"/progress")
      render_async(progress)
      assert has_element?(progress, "#version-2", "Removed")
      assert has_element?(progress, "#version-2", "Docker")
      assert has_element?(progress, "#version-1", "First plan")
      assert has_element?(progress, "#done-steps li")
    end
  end

  test "demo guest lands on a living path", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    assert redirected_to(conn) == ~p"/today"

    # stored session cards: the topic lists and cards would chain past the test
    {guest, _at} = conn |> get_session(:user_token) |> Accounts.get_user_by_session_token()
    session_cards_fixture(Scope.for_user(guest))

    {:ok, today, _html} = conn |> recycle() |> live(~p"/today")
    # the lead step's transfer notes are asked for on mount; let them finish
    render_async(today)
    assert has_element?(today, "#session")
    assert has_element?(today, "#budget")

    {:ok, progress, _html} = conn |> recycle() |> live(~p"/progress")
    # the replan's explanation is asked for on mount; let it finish
    render_async(progress)
    assert has_element?(progress, "#done-steps")

    assert progress
           |> element("#done-steps")
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("li")
           |> Enum.count() == 2
  end
end
