defmodule UformWeb.AskAgainHoldTest do
  @moduledoc """
  Ask again that fails at once (a fault, a refused request) still shows the
  button busy for a moment, so the press visibly did something: the coach
  notes on Today, the readiness check's self-check and Progress's replan
  explanation all hold the retry for `:ask_again_hold_ms`.

  Not async: the hold is application config, 0 for every other test.
  """
  use UformWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths
  alias Uform.Profiles

  @hold 150

  setup :register_and_log_in_user

  setup do
    previous = Application.get_env(:uform, :ask_again_hold_ms)
    Application.put_env(:uform, :ask_again_hold_ms, @hold)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:uform, :ask_again_hold_ms, previous),
        else: Application.delete_env(:uform, :ask_again_hold_ms)
    end)
  end

  # Presses Ask again and waits for the retry to settle: how long it stayed busy, in ms.
  defp busy_ms(view, button) do
    started = System.monotonic_time(:millisecond)
    view |> element(button) |> render_click()
    render_async(view, 2_000)
    System.monotonic_time(:millisecond) - started
  end

  test "Today's coach notes hold a retry that fails again", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    script_llm(self(), %{transfer_notes: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/today")
    render_async(view, 2_000)
    assert has_element?(view, "#coach-notes-badge[data-status=fallback]")

    assert busy_ms(view, "#coach-notes-refresh") >= @hold
    assert has_element?(view, "#coach-notes-refresh[aria-busy=false]")
    assert has_element?(view, "#coach-notes-badge[data-status=fallback]", "AI is overloaded")
  end

  test "the readiness self-check holds a retry that fails again", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)
    script_llm(self(), %{readiness_questions: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#check-me") |> render_click()
    render_async(view, 2_000)
    assert has_element?(view, "#readiness-self-check")

    assert busy_ms(view, "#readiness-retry") >= @hold
    assert has_element?(view, "#readiness-retry[aria-busy=false]")
    assert has_element?(view, "#readiness-self-check")
  end

  test "Progress's replan explanation holds a retry that fails again", %{
    conn: conn,
    scope: scope
  } do
    today = Date.utc_today()
    path_fixture(scope, today)
    {:ok, _} = Profiles.exclude_goal_skill(scope, "docker")
    {:ok, _v2} = Paths.generate(scope, today)
    script_llm(self(), %{explain_replan: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/progress")
    render_async(view, 2_000)
    assert has_element?(view, "#replan-explanation [data-status=fallback]")

    assert busy_ms(view, "#replan-explanation-refresh") >= @hold
    assert has_element?(view, "#replan-explanation-refresh[aria-busy=false]")
    assert has_element?(view, "#replan-explanation [data-status=fallback]")
  end
end
