defmodule UformWeb.DomainLiveTest do
  @moduledoc """
  The domain page (D14): the coach drafts a skill map for a field outside
  software, or the learner builds one by hand when the AI fails; they edit
  it and see it planned on their own week.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Uform.LLMFixtures
  import Uform.ProfilesFixtures

  alias Uform.Coach.DomainDraft
  alias Uform.LLM.Fake
  alias Uform.Profiles
  alias UformWeb.Format

  @topic "underwater photography"

  setup :register_and_log_in_user

  defp draft(view, topic) do
    view |> form("#topic-form", %{"topic" => topic}) |> render_submit()
  end

  # The fixture's draft, as the coach turns it into a pack.
  defp fixture_pack do
    {:ok, pack} = DomainDraft.parse(response(:draft_domain_pack).json, @topic)
    pack
  end

  # A draft call that waits for `:go`, so the test sees it loading.
  defp script_waiting_draft do
    script_llm(self(), %{
      draft_domain_pack: fn request ->
        receive do
          :go -> Fake.complete(request)
        end
      end
    })
  end

  defp drafted_view(conn) do
    script_waiting_draft()
    {:ok, view, _html} = live(conn, ~p"/domain")
    draft(view, @topic)
    assert_receive {:llm_call, :draft_domain_pack, pid}
    send(pid, :go)
    render_async(view, 1000)
    view
  end

  describe "with a profile" do
    setup %{scope: scope} do
      profile_fixture(scope)
      :ok
    end

    test "drafting shows the coach's map, planned on the learner's week", %{
      conn: conn,
      scope: scope
    } do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")
      assert has_element?(view, "#topic-form button[type=submit]", "Draft a skill map")

      draft(view, @topic)
      assert_receive {:llm_call, :draft_domain_pack, pid}
      assert has_element?(view, "#draft-loading #draft-badge[data-status=loading]")
      assert has_element?(view, "#draft-loading", "Drafting takes up to a minute")
      refute has_element?(view, "#pack-form")

      send(pid, :go)
      render_async(view, 1000)

      assert has_element?(view, "#draft-badge[data-status=ai]")
      refute has_element?(view, "#draft-loading")
      assert has_element?(view, "#pack-skill-0-name[value='Dive certification']")
      assert has_element?(view, "#pack-skill-9-name[value='Colour correction in post']")
      refute has_element?(view, "#pack-skill-10")
      assert has_element?(view, "#pack-skill-1-requires", "Dive certification")
      assert has_element?(view, "#pack-skill-1-level option[selected][value='3']", "proficient")

      today = Date.utc_today()
      {:ok, outcome} = Profiles.preview_pack(scope, fixture_pack(), today)
      {:ok, schedule} = outcome.paces.steady

      assert has_element?(view, "#pack-preview #pack-graph-node-u-buoyancy-control")
      assert has_element?(view, "#pack-finish", Format.date(schedule.finish_on, today))
      assert has_element?(view, "#pack-total", Format.duration(outcome.plan.total_minutes))
      # the steps in the plan's order, which isn't the map's
      [first | _] = outcome.plan.steps
      assert first.name != "Dive certification"
      assert has_element?(view, "#pack-steps li:first-child", first.name)
      assert has_element?(view, "#pack-steps li", "Dive certification")
      refute has_element?(view, "#pack-errors")
    end

    test "removing a row updates the preview", %{conn: conn} do
      view = drafted_view(conn)
      total = view |> element("#pack-total") |> render()

      view |> form("#pack-form") |> render_change(%{"pack" => %{"skills_drop" => ["", "0"]}})

      refute has_element?(view, "#pack-skill-9")
      refute has_element?(view, "input[value='Dive certification']")
      refute has_element?(view, "#pack-graph-node-u-dive-certification")
      refute has_element?(view, "#pack-steps li", "Dive certification")
      assert has_element?(view, "#pack-graph-node-u-buoyancy-control")
      # buoyancy control built on the dropped row, and no longer does
      refute has_element?(view, "#pack-skill-0-requires")
      assert view |> element("#pack-total") |> render() != total
    end

    test "renaming a row to another's name says so and holds the preview", %{conn: conn} do
      view = drafted_view(conn)

      view
      |> form("#pack-form", %{
        "pack" => %{"skills" => %{"1" => %{"name" => "Dive certification"}}}
      })
      |> render_change()

      assert has_element?(view, "#pack-skill-1", "already in this map")
      assert has_element?(view, "#pack-skill-1-name[aria-invalid=true]")
      refute has_element?(view, "#pack-graph")
      assert has_element?(view, "#pack-preview-waiting")
    end

    test "adding a row gives a blank one to fill in", %{conn: conn} do
      view = drafted_view(conn)
      sort = Enum.map(0..9, &to_string/1) ++ ["new"]

      view |> form("#pack-form") |> render_change(%{"pack" => %{"skills_sort" => sort}})

      assert has_element?(view, "#pack-skill-10-name")
      refute has_element?(view, "#pack-skill-10-name[value]")
    end

    test "a blank topic shows the inline error, and no call is made", %{conn: conn} do
      script_llm(self())
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, "   ")

      assert has_element?(view, "#topic[aria-invalid=true]")
      assert has_element?(view, "#topic-form", "Name the field you want to learn")
      refute has_element?(view, "#draft-loading")
      refute_received {:llm_call, _kind, _pid}
    end

    test "when the AI times out, one blank row is there to build the map by hand", %{conn: conn} do
      script_llm(self(), %{draft_domain_pack: fn _request -> error(:timeout) end})
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, "pottery")
      render_async(view, 1000)

      assert has_element?(view, "#draft-badge[data-status=fallback]", "Build it by hand")
      assert has_element?(view, "#draft-badge", "AI took too long")
      assert has_element?(view, "#pack-skill-0-name")
      refute has_element?(view, "#pack-skill-1")
      refute has_element?(view, "#pack-graph")
      # the blank row waits to be filled in: nothing is marked wrong yet
      refute has_element?(view, "#pack-skill-0 [aria-invalid]")
      assert has_element?(view, "#pack-preview-waiting")

      view
      |> form("#pack-form", %{
        "pack" => %{
          "skills" => %{"0" => %{"name" => "Wedging clay", "level" => "1", "hours" => "2"}}
        }
      })
      |> render_change()

      assert has_element?(view, "#pack-graph-node-u-wedging-clay")
      assert has_element?(view, "#pack-steps li", "Wedging clay")
    end

    test "a change to the profile re-plans the preview", %{conn: conn, scope: scope} do
      view = drafted_view(conn)
      assert has_element?(view, "#pack-finish", "Steady pace")

      profile_fixture(scope, %{"pace" => "gentle"})

      assert has_element?(view, "#pack-finish", "Gentle pace")
    end

    test "pressing Draft twice makes one call", %{conn: conn} do
      script_waiting_draft()
      {:ok, view, _html} = live(conn, ~p"/domain")

      draft(view, @topic)
      draft(view, @topic)

      assert_receive {:llm_call, :draft_domain_pack, pid}
      refute_receive {:llm_call, :draft_domain_pack, _pid}, 100

      send(pid, :go)
      render_async(view, 1000)
      assert has_element?(view, "#draft-badge[data-status=ai]")
    end
  end

  test "without a profile, the page sends the learner to set one up", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/domain")

    assert has_element?(view, "#no-profile a[href='/profile']")
    refute has_element?(view, "#topic-form")
  end
end
