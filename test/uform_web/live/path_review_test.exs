defmodule UformWeb.PathReviewTest do
  @moduledoc """
  Path after the UI review (M3.5, D9): the steps read as a ledger (the
  note and reasons behind a disclosure on every row but the current one,
  the experience line once), focus follows Skip and Restore, the skipped
  step's transfer keeps its colours, and the summary reads as one line.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Uform.{Demo, Paths}
  alias UformWeb.{Format, PlanText}

  setup :register_and_log_in_user

  setup %{scope: scope} do
    today = Date.utc_today()
    {:ok, _path} = Demo.seed(scope, today)
    {:ok, progress} = Paths.progress(scope, today)
    %{progress: progress}
  end

  defp pending(progress), do: Enum.filter(progress.path.steps, &(&1.status == :pending))

  test "rows but the current one keep their note and reasons behind a disclosure", %{
    conn: conn,
    progress: progress
  } do
    {:ok, view, _html} = live(conn, ~p"/path")
    current = progress.next_step
    linux = Enum.find(progress.path.steps, &(&1.skill_key == "linux"))
    why = "step-#{linux.id}-why"

    assert has_element?(view, "##{why}-toggle[aria-expanded=false][aria-controls=#{why}]")
    assert has_element?(view, "##{why}.hidden", "Recommended for this goal")
    refute has_element?(view, "#step-#{current.id}-why-toggle")
    assert has_element?(view, "#step-#{current.id}", "Goal requires it")
  end

  test "the experience line is said once, for the list", %{conn: conn, progress: progress} do
    {:ok, view, _html} = live(conn, ~p"/path")
    linux = Enum.find(progress.path.steps, &(&1.skill_key == "linux"))

    assert has_element?(view, "#steps-experience", "−10% for experience")
    refute has_element?(view, "#step-#{linux.id}", "for experience")
  end

  test "Skip moves focus to the next row's Skip and says where to restore it", %{
    conn: conn,
    progress: progress
  } do
    {:ok, view, _html} = live(conn, ~p"/path")
    [first, second | _] = pending(progress)

    view |> element("#skip-#{first.id}") |> render_click()

    assert_push_event(view, "focus", %{to: to})
    assert to == "#skip-#{second.id}"
    assert has_element?(view, "#flash-info", "Skipped #{first.name}. Restore it under Skipped.")
  end

  test "after the last row, Skip moves focus to that step's Restore", %{
    conn: conn,
    progress: progress
  } do
    {:ok, view, _html} = live(conn, ~p"/path")
    last = progress |> pending() |> List.last()

    view |> element("#skip-#{last.id}") |> render_click()

    assert_push_event(view, "focus", %{to: to})
    assert to == "#restore-#{last.id}"
  end

  test "Restore moves focus to the restored row's Skip", %{conn: conn, progress: progress} do
    {:ok, view, _html} = live(conn, ~p"/path")
    [step | _] = pending(progress)

    view |> element("#skip-#{step.id}") |> render_click()
    assert_push_event(view, "focus", %{to: _after_skip})
    view |> element("#restore-#{step.id}") |> render_click()

    assert_push_event(view, "focus", %{to: to})
    assert to == "#skip-#{step.id}"
  end

  test "Skip and Restore are named without a stray space", %{conn: conn, progress: progress} do
    {:ok, view, _html} = live(conn, ~p"/path")
    [step | _] = pending(progress)

    assert has_element?(view, ~s(#skip-#{step.id}[aria-label="Skip, I know it: #{step.name}"]))
    view |> element("#skip-#{step.id}") |> render_click()
    assert has_element?(view, ~s(#restore-#{step.id}[aria-label="Restore: #{step.name}"]))
  end

  test "a skipped step's transfer keeps its saving in cool", %{conn: conn, progress: progress} do
    {:ok, view, _html} = live(conn, ~p"/path")
    fp = Enum.find(progress.path.steps, &(&1.status == :skipped))

    assert has_element?(view, "#skipped-#{fp.id} .text-cool", Format.discount(fp.discount))
    assert has_element?(view, "#skipped-#{fp.id}", "leaves under")
  end

  test "the summary reads as one plain line, with the finish date", %{
    conn: conn,
    progress: progress
  } do
    {:ok, view, _html} = live(conn, ~p"/path")
    finish = Format.date(PlanText.finish_on(progress), Date.utc_today())

    line =
      "#{progress.step_count} steps, #{Format.duration(progress.remaining_minutes)}, " <>
        "finishing #{finish}, version #{progress.path.version}"

    assert has_element?(view, "#path-summary > .sr-only", line)
    assert has_element?(view, "#path-summary > [aria-hidden=true]")
  end
end
