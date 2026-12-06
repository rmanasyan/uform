defmodule UformWeb.GapsProfileReviewTest do
  @moduledoc """
  Gaps and Profile after the UI review (M3.5, D9): sheets sit above the
  toasts and keep focus where it opened, the confirm buttons read in their
  DOM order, Gaps drops the "Added" provenance, labels its total and folds
  what it leaves out into one surface; Profile's rows are one line with a
  compact picker, a years error runs under the row in words that say what
  to fix, Save is quiet at rest and saving keeps your place, and the
  skeleton takes the step's shape.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.ProfilesFixtures

  setup :register_and_log_in_user

  describe "Gaps" do
    setup %{scope: scope} do
      %{path: path_fixture(scope, Date.utc_today())}
    end

    test "a gap row shows no Added provenance; a custom skill still says Custom", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      refute has_element?(view, "#to-learn [title='Added to the kit graph by uform']")
      refute has_element?(view, "#left-out [title='Added to the kit graph by uform']")

      view |> element("#add-skill") |> render_click()

      view
      |> form("#custom-skill-form", %{"custom_skill" => %{"name" => "Ash Framework"}})
      |> render_submit()

      assert has_element?(view, "#gap-u-ash-framework", "Custom")
    end

    test "the total says it is the whole plan's study", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")

      assert has_element?(view, "#to-learn-total", "of study in all.")
    end

    test "what the plan leaves out is one surface with three groups", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/gaps")
      view |> element("#remove-docker") |> render_click()

      # the fixture's profile meets no goal skill outright, so "You already
      # know" is left out while transfer covers one
      refute has_element?(view, "#known")
      assert has_element?(view, "#left-out #covered", "Covered by what you know")
      assert has_element?(view, "#left-out #removed #removed-docker")

      html = render(view)
      refute html =~ "leaves these out of your path"
    end

    test "the confirm sheet's buttons read in their DOM order: Keep it, then Remove", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/gaps")
      view |> element("#remove-sql") |> render_click()

      ids =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#confirm-remove button[id]")
        |> LazyHTML.attribute("id")

      assert ids == ["cancel-remove", "confirm-remove-button"]
    end
  end

  describe "Profile" do
    setup %{scope: scope} do
      %{path: path_fixture(scope, Date.utc_today())}
    end

    test "a skill row sets the compact level picker inline", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#skill-javascript #level-javascript[data-size=compact]")
      refute has_element?(view, "#level-javascript label > span[aria-hidden=true]")
    end

    test "a negative years shows under the row and says what to fix", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> form("#skills-form", %{"profile" => %{"skills" => %{"0" => %{"years" => "-2"}}}})
      |> render_change()

      assert has_element?(view, "#skill-javascript > div > #years-javascript-error-0")
      assert has_element?(view, "#years-javascript-error-0", "Years can't be negative.")

      assert has_element?(
               view,
               "#years-javascript[aria-invalid=true][aria-describedby=years-javascript-error-0]"
             )

      refute has_element?(view, "#skill-javascript", "greater than or equal")
    end

    test "Save is quiet and disabled at rest, and says why", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#save-skills[disabled]")
      refute has_element?(view, "#save-skills.bg-primary")
      assert has_element?(view, "#skills-form", "No unsaved changes.")
    end

    test "saving from the bar keeps your place: focus goes to the head if it was lost", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> form("#skills-form", %{"profile" => %{"skills" => %{"0" => %{"level" => "3"}}}})
      |> render_change()

      assert has_element?(view, "#save-row-skills[data-unsaved] #save-skills:not([disabled])")
      view |> form("#skills-form") |> render_submit()

      assert_push_event(view, "focus", %{to: "#skills-title", if_lost: true, keep_scroll: true})
    end

    test "the skeleton takes the shape of the step it opens on", %{conn: conn} do
      shapes = ~w(skills goal availability)

      for step <- shapes do
        html = conn |> get(~p"/profile?step=#{step}") |> html_response(200)
        doc = LazyHTML.from_document(html)

        # each shape's root names itself, so a wrong branch can't pass
        for shape <- shapes do
          count = doc |> LazyHTML.query("#profile-loading [data-shape=#{shape}]") |> Enum.count()
          assert count == if(shape == step, do: 1, else: 0), "?step=#{step} drew #{shape}"
        end
      end
    end
  end
end
