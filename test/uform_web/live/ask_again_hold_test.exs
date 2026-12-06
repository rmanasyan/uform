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
    previous = Application.fetch_env!(:uform, :ask_again_hold_ms)
    Application.put_env(:uform, :ask_again_hold_ms, @hold)
    on_exit(fn -> Application.put_env(:uform, :ask_again_hold_ms, previous) end)
  end

  # Presses Ask again and waits for the retry to settle: how long it stayed
  # busy, in ms, and the page as the press left it.
  defp press(view, button) do
    started = System.monotonic_time(:millisecond)
    busy = view |> element(button) |> render_click() |> LazyHTML.from_fragment()
    render_async(view, 2_000)
    {System.monotonic_time(:millisecond) - started, busy}
  end

  # While it asks, the badge keeps its words and tint (so Ask again beside it
  # never moves) and reads "Asking again"; once settled it reads the outcome.
  defp assert_badge_kept(busy, view, badge, status) do
    assert busy |> LazyHTML.query("#{badge}[data-status=#{status}]") |> Enum.count() == 1
    assert busy |> LazyHTML.query("#{badge} .sr-only") |> LazyHTML.text() == "Asking again"
    refute has_element?(view, "#{badge} .sr-only")
  end

  test "Today's coach notes hold a retry that fails", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    session_cards_fixture(scope)
    # stored notes with something behind Reference, so the zone shows
    {:ok, %{next_step: step}} = Paths.progress(scope, Date.utc_today())
    reference_notes_fixture(scope, step.id)
    script_llm(self(), %{transfer_notes: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/today")
    assert has_element?(view, "#coach-notes-badge[data-status=cached]")

    {ms, busy} = press(view, "#coach-notes-refresh")
    assert ms >= @hold
    assert_badge_kept(busy, view, "#coach-notes-badge", :cached)
    assert has_element?(view, "#coach-notes-refresh[aria-busy=false]")
    assert has_element?(view, "#coach-notes-badge[data-status=cached]", "AI is overloaded")
  end

  test "the readiness self-check holds a retry that fails again", %{conn: conn, scope: scope} do
    path_fixture(scope, Date.utc_today())
    coach_notes_fixture(scope)
    script_llm(self(), %{readiness_questions: fn _ -> error(:overloaded) end})
    {:ok, view, _html} = live(conn, ~p"/today")
    view |> element("#check-me") |> render_click()
    render_async(view, 2_000)
    assert has_element?(view, "#readiness-self-check")

    {ms, busy} = press(view, "#readiness-retry")
    assert ms >= @hold
    assert_badge_kept(busy, view, "#readiness-badge", :fallback)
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

    {ms, busy} = press(view, "#replan-explanation-refresh")
    assert ms >= @hold
    assert_badge_kept(busy, view, "#replan-explanation-badge", :fallback)

    assert busy |> LazyHTML.query("#replan-explanation-badge") |> LazyHTML.text() =~
             "Standard summary"

    assert has_element?(view, "#replan-explanation-refresh[aria-busy=false]")
    assert has_element?(view, "#replan-explanation [data-status=fallback]")
  end
end
