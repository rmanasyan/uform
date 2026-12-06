defmodule UformWeb.GapsLiveTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  alias Uform.Paths
  alias Uform.Planning.Estimator
  alias Uform.Profiles
  alias UformWeb.Format

  setup :register_and_log_in_user

  describe "with a path" do
    setup %{scope: scope} do
      %{path: path_fixture(scope, Date.utc_today())}
    end

    test "shows goal skills, prerequisites and known skills", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "#to-learn #for-goal #gap-elixir", "Goal requires it")
      assert has_element?(view, "#to-learn #needed-first #gap-sql", "Needed for Ecto")
      refute has_element?(view, "#for-goal #gap-sql")
      assert has_element?(view, "#gap-liveview", "from React.js")

      # planner-skipped skills have their own heading, apart from "You already know"
      assert has_element?(
               view,
               "#covered #known-functional-programming",
               "from React.js leaves under #{String.replace(Format.duration(Estimator.skip_below_minutes()), " ", "\u00A0")}"
             )

      assert has_element?(view, "#covered", "Covered by what you know")
      refute has_element?(view, "#known #known-functional-programming")
      refute has_element?(view, "#gap-functional-programming")
    end

    test "a skill done in the path shows as known, as on the Path screen", %{
      conn: conn,
      scope: scope
    } do
      elixir = Enum.find(Paths.active_path(scope).steps, &(&1.skill_key == "elixir"))
      {:ok, _step} = Paths.complete_step(scope, elixir.id)

      {:ok, view, _html} = live(conn, ~p"/gaps")

      refute has_element?(view, "#gap-elixir")
      assert has_element?(view, "#known #known-elixir", "Done in your path")
    end

    test "a catalog key that isn't a gap is refused and writes nothing", %{
      conn: conn,
      scope: scope
    } do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      render_click(view, "exclude", %{"key" => "rust"})
      assert has_element?(view, "#flash-error", "isn't in your plan")

      render_click(view, "ask_remove", %{"key" => "rust"})
      refute has_element?(view, "#confirm-remove")

      goal_keys = Enum.map(Profiles.get_profile(scope).active_goal.goal_skills, & &1.skill_key)
      refute "rust" in goal_keys
      assert length(Paths.list_versions(scope)) == 1
    end

    test "an optional goal skill is recommended, not required", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "#gap-docker", "Recommended for this goal")
      refute has_element?(view, "#gap-docker", "Goal requires it")
      assert has_element?(view, "#gap-elixir", "Goal requires it")
    end

    test "removing a prerequisite warns, then treats it as known", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#remove-sql") |> render_click()
      assert has_element?(view, "#confirm-remove", "PostgreSQL")
      assert Paths.active_path(scope).version == 1

      view |> element("#confirm-remove-button") |> render_click()

      refute has_element?(view, "#confirm-remove")
      refute has_element?(view, "#gap-sql")
      assert has_element?(view, "#removed #removed-sql", "Treated as known")
      assert has_element?(view, "#flash-info", "Removed SQL. Path updated to version 2.")

      path = Paths.active_path(scope)
      assert path.version == 2
      assert Enum.any?(path.diff["removed"], &match?(%{"key" => "sql"}, &1))
    end

    test "cancelling the warning keeps the skill", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#remove-sql") |> render_click()
      render_click(view, "cancel_remove", %{})

      refute has_element?(view, "#confirm-remove")
      assert has_element?(view, "#gap-sql")
      assert Paths.active_path(scope).version == 1
    end

    test "removing a goal skill needs no confirmation", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#remove-docker") |> render_click()

      refute has_element?(view, "#confirm-remove")
      refute has_element?(view, "#gap-docker")
      assert has_element?(view, "#removed #removed-docker")
      assert Paths.active_path(scope).version == 2
    end

    test "adding back restores it", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#remove-docker") |> render_click()
      view |> element("#include-docker") |> render_click()

      assert has_element?(view, "#for-goal #gap-docker")
      refute has_element?(view, "#removed-docker")
      assert has_element?(view, "#flash-info", "Added back Docker. Path updated to version 3.")
      assert Paths.active_path(scope).version == 3
    end

    test "adds a catalog skill at a target level", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#add-skill") |> render_click()
      assert has_element?(view, "#add-skill-sheet")

      view |> form("#catalog-form", %{"q" => "elixir"}) |> render_change()
      assert has_element?(view, "#catalog-elixir[disabled]")
      assert has_element?(view, "#catalog-results", "in your goal")

      view |> form("#catalog-form", %{"q" => "graph"}) |> render_change()
      assert has_element?(view, "#catalog-graphql")
      refute has_element?(view, "#catalog-graphql[disabled]")

      view
      |> form("#catalog-form", %{"q" => "graph", "key" => "graphql", "level" => "2"})
      |> render_submit()

      refute has_element?(view, "#add-skill-sheet")
      assert has_element?(view, "#for-goal #gap-graphql")
      assert has_element?(view, "#flash-info", "Added GraphQL. Path updated to version 2.")

      goal_skill =
        Enum.find(
          Profiles.get_profile(scope).active_goal.goal_skills,
          &(&1.skill_key == "graphql")
        )

      assert %{origin: :user, target_level: 2, excluded: false} = goal_skill
    end

    test "adds a custom skill", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#add-skill") |> render_click()

      view
      |> form("#custom-skill-form", %{
        "custom_skill" => %{"name" => "Ash Framework", "builds_on" => "elixir", "level" => "2"}
      })
      |> render_submit()

      assert has_element?(view, "#for-goal #gap-u-ash-framework")
      assert has_element?(view, "#flash-info", "Added Ash Framework.")

      assert [%{key: "u-ash-framework", prerequisites: [%{key: "elixir", min_level: 2}]}] =
               Profiles.list_custom_skills(scope)
    end

    test "a custom skill needs a name", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#add-skill") |> render_click()

      view
      |> form("#custom-skill-form", %{"custom_skill" => %{"name" => "", "builds_on" => ""}})
      |> render_submit()

      assert has_element?(view, "#add-skill-sheet #custom-skill-form", "can't be blank")
      assert has_element?(view, "#flash-error")
      assert Profiles.list_custom_skills(scope) == []
      assert Paths.active_path(scope).version == 1
    end

    test "unknown key is rejected", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      render_click(view, "exclude", %{"key" => "nope"})

      assert has_element?(view, "#flash-error")
      assert has_element?(view, "#gap-elixir")
      assert length(Paths.list_versions(scope)) == 1
    end

    test "malformed events change nothing and keep the view alive", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      view |> element("#add-skill") |> render_click()
      render_change(view, "custom_change", %{})
      render_click(view, "add_custom", %{})

      assert has_element?(view, "#flash-error", "Enter a name")
      assert has_element?(view, "#add-skill-sheet")

      render_click(view, "exclude", %{})
      assert has_element?(view, "#gap-docker")
      assert Profiles.list_custom_skills(scope) == []
      assert length(Paths.list_versions(scope)) == 1
    end

    test "a second tab refreshes and no extra version is made", %{conn: conn, scope: scope} do
      {:ok, view, _html} = live(conn, ~p"/gaps")
      {:ok, other, _html} = live(conn, ~p"/gaps")

      view |> element("#remove-docker") |> render_click()

      assert has_element?(other, "#removed #removed-docker")
      refute has_element?(other, "#gap-docker")
      assert length(Paths.list_versions(scope)) == 2
    end
  end

  test "no goal shows the way back", %{conn: conn, scope: scope} do
    profile_fixture(scope)

    {:ok, view, _html} = live(conn, ~p"/gaps")

    assert has_element?(view, "#no-goal a[href='/profile?step=goal']")
    refute has_element?(view, "#to-learn")
  end

  test "no profile points to the profile", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/gaps")

    assert has_element?(view, "#no-profile a[href='/profile']")
  end

  test "the first render shows a skeleton until the socket connects", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())

    html = conn |> get(~p"/gaps") |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.query(document, "#gaps-loading") |> Enum.count() == 1
    assert LazyHTML.query(document, "#to-learn") |> Enum.empty?()
  end
end
