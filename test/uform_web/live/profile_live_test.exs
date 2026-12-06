defmodule UformWeb.ProfileLiveTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Paths
  alias Uform.Profiles

  setup :register_and_log_in_user

  describe "create mode" do
    test "fresh user builds a path through the wizard", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#step-skills[aria-current=step]")

      view |> form("#skill-search-form", %{"q" => "elix"}) |> render_change()
      assert has_element?(view, "#add-skill-elixir")

      view |> form("#skill-search-form", %{"q" => "react"}) |> render_change()
      view |> element("#add-skill-reactjs") |> render_click()
      assert has_element?(view, "#skill-reactjs")
      refute has_element?(view, "#add-skill-reactjs")

      view
      |> form("#skills-form", %{"profile" => %{"skills" => %{"0" => %{"level" => "4"}}}})
      |> render_change()

      view |> form("#skills-form") |> render_submit()
      assert_patch(view, ~p"/profile?step=goal")
      assert Profiles.get_profile(scope) == nil

      view
      |> form("#goal-form", %{"goal" => "elixir-backend-developer"})
      |> render_change()

      view |> form("#goal-form") |> render_submit()
      assert_patch(view, ~p"/profile?step=availability")
      assert has_element?(view, "#build-path")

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

      profile = Profiles.get_profile(scope)
      assert [%{skill_key: "reactjs", level: 4}] = profile.skills
      assert profile.study_days == [1, 3, 5]
      assert profile.weekly_minutes == 300
      assert profile.active_goal.title == "Elixir Backend Developer"
      assert Paths.active_path(scope).version == 1
    end

    test "no study days keeps you on availability", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=availability")

      view
      |> form("#availability-form", %{"profile" => %{"study_days" => [""]}})
      |> render_submit()

      assert has_element?(view, "#step-availability[aria-current=step]")
      assert has_element?(view, "#study-days", "must include at least one day")
      assert Profiles.get_profile(scope) == nil
    end

    test "building without a goal sends you back to the goal step", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=availability")

      view |> form("#availability-form") |> render_submit()

      assert_patch(view, ~p"/profile?step=goal")
      assert has_element?(view, "#goal-error")
      assert Profiles.get_profile(scope) == nil
    end

    test "removing a skill takes it off the list", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view |> form("#skill-search-form", %{"q" => "sql"}) |> render_change()
      view |> element("#add-skill-sql") |> render_click()
      assert has_element?(view, "#skill-sql")

      view |> element("#remove-skill-sql") |> render_click()
      refute has_element?(view, "#skill-sql")
    end

    test "an unknown skill key shows an error and adds nothing", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      render_click(view, "add_skill", %{"key" => "not-a-skill"})

      assert has_element?(view, "#flash-error", "isn't in the catalog")
      assert has_element?(view, "#no-skills")
    end

    test "malformed search, add and remove events keep the view alive", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      render_change(view, "search", %{})
      refute has_element?(view, "#flash-error")

      render_click(view, "add_skill", %{})
      assert has_element?(view, "#flash-error")

      render_click(view, "remove_skill", %{})
      assert has_element?(view, "#flash-error")
      assert has_element?(view, "#skill-search-form")
      assert has_element?(view, "#no-skills")
    end

    test "the first render shows a skeleton until the socket connects", %{conn: conn} do
      html = conn |> get(~p"/profile") |> html_response(200)
      document = LazyHTML.from_document(html)

      assert LazyHTML.query(document, "#profile-loading") |> Enum.count() == 1
      assert LazyHTML.query(document, "#skills-form") |> Enum.empty?()
    end

    test "an unknown step shows the skills step", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=nope")

      assert has_element?(view, "#step-skills[aria-current=step]")
      assert has_element?(view, "#skill-search-form")
    end
  end

  describe "edit mode" do
    setup %{scope: scope} do
      %{path: path_fixture(scope, Date.utc_today())}
    end

    test "editing the goal creates a new version", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

      assert has_element?(view, "#goal-elixir-backend-developer[checked]")

      view |> form("#goal-form", %{"goal" => "elixir-phoenix-stack"}) |> render_change()
      view |> form("#goal-form") |> render_submit()

      assert Paths.active_path(scope).version == 2
      assert has_element?(view, "#flash-info", "version 2")
    end

    test "editing availability does not create a version", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=availability")

      view
      |> form("#availability-form", %{"profile" => %{"weekly_minutes" => "600"}})
      |> render_submit()

      assert has_element?(view, "#flash-info", "Saved.")
      assert Paths.active_path(scope).version == 1
      assert Profiles.get_profile(scope).weekly_minutes == 600
    end

    test "an unsaved change shows a bar with the save button until it's saved", %{
      conn: conn,
      scope: scope
    } do
      {:ok, view, _html} = live(conn, ~p"/profile")
      assert has_element?(view, "#save-row-skills:not([data-unsaved])")

      # the fixture's skills by key: javascript, reactjs, sql
      view
      |> form("#skills-form", %{"profile" => %{"skills" => %{"0" => %{"level" => "3"}}}})
      |> render_change()

      assert has_element?(view, "#save-row-skills[data-unsaved]", "Unsaved changes")
      assert has_element?(view, "#save-row-skills[data-unsaved] #save-skills")

      view |> form("#skills-form") |> render_submit()

      assert has_element?(view, "#save-row-skills:not([data-unsaved])")
      assert has_element?(view, "#save-skills")
      javascript = Enum.find(Profiles.get_profile(scope).skills, &(&1.skill_key == "javascript"))
      assert javascript.level == 3
    end

    test "the week and the goal show the bar for their own changes", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile?step=availability")
      assert has_element?(view, "#save-row-availability:not([data-unsaved])")

      view
      |> form("#availability-form", %{"profile" => %{"weekly_minutes" => "600"}})
      |> render_change()

      assert has_element?(view, "#save-row-availability[data-unsaved] #save-availability")

      {:ok, view, _html} = live(conn, ~p"/profile?step=goal")
      assert has_element?(view, "#save-row-goal:not([data-unsaved])")
      view |> form("#goal-form", %{"goal" => "elixir-phoenix-stack"}) |> render_change()
      assert has_element?(view, "#save-row-goal[data-unsaved] #save-goal")
    end

    test "saving skills updates the path", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#save-skills")
      view |> element("#remove-skill-sql") |> render_click()
      view |> form("#skills-form") |> render_submit()

      keys = Enum.map(Profiles.get_profile(scope).skills, & &1.skill_key)
      refute "sql" in keys
      assert Paths.active_path(scope).version == 2
      assert has_element?(view, "#flash-info", "Path updated to version 2")
    end
  end
end
