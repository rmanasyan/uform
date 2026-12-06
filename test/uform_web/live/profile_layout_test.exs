defmodule UformWeb.ProfileLayoutTest do
  @moduledoc """
  The profile wizard after the Hallmark redesign (M3.5, D9): skills are
  dense rows with the level picker inline, and focus lands on a sensible
  control when a step changes, a submit fails or a skill row is removed.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  setup :register_and_log_in_user

  @first_invalid ":is(input, select, textarea)[aria-invalid=true]"

  defp add_skill(view, query, key) do
    view |> form("#skill-search-form", %{"q" => query}) |> render_change()
    view |> element("#add-skill-#{key}") |> render_click()
  end

  test "a skill row holds its years, its remove button and its level picker", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profile")
    add_skill(view, "react", "reactjs")

    assert has_element?(view, "#skill-reactjs #years-reactjs")
    assert has_element?(view, "#skill-reactjs #remove-skill-reactjs")
    assert has_element?(view, "#skill-reactjs #level-reactjs[role=radiogroup]")
    assert has_element?(view, "#add-skill-react-native[aria-label='Add React Native']")
  end

  test "a step change moves focus to the new step's head", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profile")
    refute_push_event(view, "focus", _)

    view |> form("#skills-form") |> render_submit()
    assert_push_event(view, "focus", %{to: "#goal-title"})
    assert has_element?(view, "#goal-title[tabindex='-1']")

    view |> element("#step-availability") |> render_click()
    assert_push_event(view, "focus", %{to: "#availability-title"})
  end

  test "opening a step from its link moves no focus on the first render", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profile?step=goal")

    refute_push_event(view, "focus", _)
    assert has_element?(view, "#step-goal[aria-current=step]")
  end

  test "removing a skill moves focus to the next row, the one before, then the search", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/profile")
    add_skill(view, "react", "reactjs")
    add_skill(view, "sql", "sql")
    add_skill(view, "docker", "docker")

    view |> element("#remove-skill-sql") |> render_click()
    assert_push_event(view, "focus", %{to: "#remove-skill-docker"})

    view |> element("#remove-skill-docker") |> render_click()
    assert_push_event(view, "focus", %{to: "#remove-skill-reactjs"})

    view |> element("#remove-skill-reactjs") |> render_click()
    assert_push_event(view, "focus", %{to: "#skill-search"})
  end

  test "a build without study days focuses the first invalid day", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profile?step=availability")

    view
    |> form("#availability-form", %{"profile" => %{"study_days" => [""]}})
    |> render_submit()

    assert_push_event(view, "focus", %{to: @first_invalid})

    assert has_element?(
             view,
             "#study-days input[aria-invalid=true][aria-describedby=study-days-error-0]"
           )

    assert has_element?(view, "#study-days-error-0", "must include at least one day")
  end

  test "a build without a goal marks the goals and focuses the first", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profile?step=availability")

    view |> form("#availability-form") |> render_submit()

    assert_push_event(view, "focus", %{to: @first_invalid})

    assert has_element?(
             view,
             "#goal-form input[type=radio][aria-invalid=true][aria-describedby=goal-error-message]"
           )
  end
end
