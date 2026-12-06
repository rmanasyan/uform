defmodule UformWeb.PathLayoutTest do
  @moduledoc """
  The Hallmark pass on Path (M3.5, D9): it keeps the shell's column, and
  the Skipped group's lede is true for what it holds.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Uform.{Demo, Paths}
  alias Uform.Planning.Estimator
  alias UformWeb.Format

  setup :register_and_log_in_user

  setup %{scope: scope} do
    {:ok, _path} = Demo.seed(scope, Date.utc_today())
    :ok
  end

  describe "Path" do
    test "keeps the shell's one column, so the bar's edge holds between tabs", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/path")

      assert has_element?(view, "main.max-w-5xl")
      refute has_element?(view, "main.max-w-3xl")
    end

    test "the Skipped lede says why for the steps it holds", %{conn: conn, scope: scope} do
      below = String.replace(Format.duration(Estimator.skip_below_minutes()), " ", "\u00A0")
      steps = Paths.active_path(scope).steps
      planner_skipped = Enum.find(steps, &(&1.status == :skipped))

      {:ok, view, _html} = live(conn, ~p"/path")

      assert has_element?(view, "#skipped p", "under #{below} of study, so uform leaves it out")
      refute has_element?(view, "#skipped p", "well enough")
      # a skipped step takes no study time: no level change
      refute has_element?(view, "#skipped-#{planner_skipped.id} .hero-arrow-long-right-mini")

      view |> element("#skip-#{Enum.at(steps, 3).id}") |> render_click()
      assert has_element?(view, "#skipped p", "You skipped some")
    end

    test "says so when every step is skipped", %{conn: conn, scope: scope} do
      for step <- Paths.active_path(scope).steps, step.status == :done do
        {:ok, _step} = Paths.reopen_step(scope, step.id)
      end

      for step <- Paths.active_path(scope).steps, step.status == :pending do
        {:ok, _step} = Paths.skip_step(scope, step.id)
      end

      {:ok, view, _html} = live(conn, ~p"/path")

      refute has_element?(view, "#steps li")
      assert has_element?(view, "#steps + p", "every step is skipped")
    end
  end
end
