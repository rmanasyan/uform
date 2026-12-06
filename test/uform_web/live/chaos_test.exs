defmodule UformWeb.ChaosTest do
  @moduledoc """
  The chaos panel (`UFORM_CHAOS=1`): choosing a fault makes the user's next AI
  calls fail on purpose, and every coach block degrades visibly.
  """
  use UformWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.LLM.Chaos
  alias Uform.Paths

  setup :register_and_log_in_user

  defp set_chaos(enabled?) do
    previous = Application.get_env(:uform, :llm)
    Application.put_env(:uform, :llm, Keyword.put(previous, :chaos_enabled, enabled?))
    on_exit(fn -> Application.put_env(:uform, :llm, previous) end)
  end

  defp choose(view, fault) do
    view |> form("#chaos-form", %{"fault" => fault}) |> render_change()
  end

  # Notes with something behind Reference on Today's step, so its notes zone
  # shows and can be asked again.
  defp reference_notes(scope) do
    {:ok, %{next_step: step}} = Paths.progress(scope, Date.utc_today())
    reference_notes_fixture(scope, step.id)
  end

  describe "with chaos on" do
    setup %{scope: scope, user: user} do
      set_chaos(true)
      path_fixture(scope, Date.utc_today())
      coach_notes_fixture(scope)
      on_exit(fn -> Chaos.put_fault(user.id, :none) end)
      :ok
    end

    test "the panel sets the user's fault", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/today")
      assert has_element?(view, "#chaos-panel")
      assert has_element?(view, "#chaos-none[checked]")

      view |> element("#chaos-form") |> render_change(%{"fault" => "overloaded"})
      assert Chaos.fault(user.id) == :overloaded
      assert has_element?(view, "#chaos-overloaded[checked]")
    end

    test "the panel shows on every screen", %{conn: conn} do
      for path <- [~p"/today", ~p"/path", ~p"/gaps", ~p"/progress", ~p"/profile"] do
        {:ok, view, _html} = live(conn, path)
        assert has_element?(view, "#chaos-panel")
      end
    end

    test "overloaded keeps cached notes and Mark done working", %{
      conn: conn,
      scope: scope,
      user: user
    } do
      reference_notes(scope)
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/today")
      choose(view, "overloaded")
      assert Chaos.fault(user.id) == :overloaded

      view |> element("#coach-notes-refresh") |> render_click()
      render_async(view, 1_500)
      assert has_element?(view, "#coach-notes-badge", "AI is overloaded")

      view |> element("#mark-done") |> render_click()
      assert has_element?(view, "#notice")
    end

    test "an unknown or non-string fault changes nothing", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/today")

      render_click(view, "set_chaos", %{"fault" => "bogus"})
      render_click(view, "set_chaos", %{"fault" => 7})
      render_click(view, "set_chaos", %{})
      assert Chaos.fault(user.id) == :none
      assert has_element?(view, "#chaos-state", "off")
    end

    test "the chip sits in the top bar and is closed by default", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")
      assert has_element?(view, "header #chaos-panel #chaos-toggle[aria-expanded=false]")
      assert has_element?(view, "header #chaos-panel #chaos-options.invisible")
      refute has_element?(view, "main #chaos-panel")
    end

    test "the dropdown shows by a CSS rule on the chip's aria-expanded", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      # `peer-aria-expanded:` reaches only a later sibling of the `peer`, so
      # the options must follow the chip inside the panel
      assert has_element?(view, "#chaos-panel > #chaos-toggle.peer ~ #chaos-options")
      assert has_element?(view, "#chaos-options[class~='peer-aria-expanded:visible']")

      # it fades like the account menu, on the motion token reduced motion zeroes
      assert has_element?(view, "#chaos-options[class~='duration-(--motion-fast)']")
      refute has_element?(view, "#chaos-options[class~='transition-all']")

      # it turns visible at once on opening, so a Tab right after Enter lands
      # in the options; only closing waits for the fade before hiding it
      assert has_element?(
               view,
               "#chaos-options[class~='transition-[opacity,translate,visibility]']"
             )

      assert has_element?(
               view,
               "#chaos-options[class~='peer-aria-expanded:transition-[opacity,translate]']"
             )
    end

    test "beside the tabs the chip keeps one width for every fault", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      # as wide as "malformed JSON", so switching faults moves nothing on camera
      for fault <- ~w(none malformed_json) do
        choose(view, fault)
        assert has_element?(view, "#chaos-toggle[class~='shell:min-w-44']")
      end
    end

    test "beside the tabs the account button folds to its avatar", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      # the chip needs the room from `shell:` up; the name stays for screen readers
      assert has_element?(
               view,
               "#account-menu-button #account-menu-label[class~='shell:sr-only']"
             )

      # Settings has no chip, so its account button keeps the name
      {:ok, settings, _html} = live(conn, ~p"/users/settings")
      refute has_element?(settings, "#chaos-panel")
      assert has_element?(settings, "#account-menu-label")
      refute has_element?(settings, "#account-menu-label[class~='shell:sr-only']")
    end

    test "every fault has a short label for the chip" do
      for fault <- Chaos.faults() do
        html = render_component(&UformWeb.UformComponents.chaos_panel/1, chaos: %{fault: fault})
        assert html =~ "Chaos: "
      end
    end

    # On phones the chip leaves 42 px for the label: the two long ones get
    # shorter words there, and screen readers still hear the full short label.
    test "on phones the long labels fit the chip", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")

      for {fault, short, phone} <- [
            {"off_graph", "unknown skill", "off-list"},
            {"malformed_json", "malformed JSON", "JSON"}
          ] do
        choose(view, fault)
        assert has_element?(view, "#chaos-state .max-sm\\:sr-only", short)
        assert has_element?(view, "#chaos-state .sm\\:hidden[aria-hidden=true]", phone)
      end

      choose(view, "timeout")
      refute has_element?(view, "#chaos-state .sm\\:hidden")
      assert has_element?(view, "#chaos-state", "timeout")
    end

    test "the chip names the active fault", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/today")
      choose(view, "rate_limited")
      assert has_element?(view, "#chaos-state", "429")
      assert has_element?(view, "#chaos-panel fieldset legend")
    end

    test "off-graph answers fall back to keywords", %{conn: conn} do
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/profile?step=goal")
      choose(view, "off_graph")

      view
      |> form("#describe-goal-form", %{
        "describe" => %{"text" => "Backend work in Elixir and Phoenix"}
      })
      |> render_submit()

      render_async(view, 1_500)
      assert has_element?(view, "#goal-proposal", "Matched by keywords")
      assert has_element?(view, "#goal-proposal", "AI named a skill outside the catalog")
    end

    test "a refusal and a timeout say so", %{conn: conn, scope: scope} do
      reference_notes(scope)
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/today")

      choose(view, "refusal")
      view |> element("#coach-notes-refresh") |> render_click()
      render_async(view, 1_500)
      assert has_element?(view, "#coach-notes-badge", "AI declined")

      choose(view, "timeout")
      view |> element("#coach-notes-refresh") |> render_click()
      render_async(view, 1_500)
      assert has_element?(view, "#coach-notes-badge", "AI took too long")
    end
  end

  describe "with chaos off" do
    setup %{scope: scope} do
      set_chaos(false)
      path_fixture(scope, Date.utc_today())
      coach_notes_fixture(scope)
      :ok
    end

    test "there is no panel, and the event is ignored", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/today")
      refute has_element?(view, "#chaos-panel")
      assert has_element?(view, "#account-menu-label")
      refute has_element?(view, "#account-menu-label[class~='shell:sr-only']")

      render_click(view, "set_chaos", %{"fault" => "timeout"})
      assert Chaos.fault(user.id) == :none
      refute has_element?(view, "#chaos-panel")
      assert has_element?(view, "#mark-done")
    end
  end
end
