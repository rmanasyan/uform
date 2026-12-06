defmodule Uform.Coach.CoachNotesTest do
  use Uform.DataCase, async: true

  import Ecto.Query, only: [from: 2]
  import Mox
  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Accounts.Scope
  alias Uform.Coach
  alias Uform.Coach.{Fallback, Result, TransferNotes}
  alias Uform.LLM.{Mock, Request}
  alias Uform.LLMFixtures
  alias Uform.Paths

  setup :verify_on_exit!

  @today ~D[2026-12-07]

  setup do
    scope = Scope.for_user(user_fixture())
    path = path_fixture(scope, @today)
    %{scope: scope, path: path}
  end

  defp step(path, key), do: Enum.find(path.steps, &(&1.skill_key == key))

  test "an answer is :ai, cached on the step, asked with the PRD's limits", %{
    scope: scope,
    path: path
  } do
    liveview = step(path, "liveview")

    expect(Mock, :complete, fn %Request{} = request ->
      assert request.kind == :transfer_notes
      assert request.max_tokens == 3000
      assert request.effort == :low
      assert request.user_id == scope.user.id
      {:ok, LLMFixtures.response(:transfer_notes)}
    end)

    assert {:ok, %Result{status: :ai, value: %TransferNotes{} = notes, reason: nil}} =
             Coach.transfer_notes(scope, liveview.id)

    assert notes.adjust.pct == 20

    assert {:ok, %{coach: %{"notes" => stored, "model" => "claude-opus-5-5", "at" => at}}} =
             Paths.get_step(scope, liveview.id)

    assert stored == TransferNotes.to_map(notes)
    assert {:ok, _, _} = DateTime.from_iso8601(at)
  end

  test "an answer for a step replanned away mid-call is still returned, uncached", %{
    scope: scope,
    path: path
  } do
    liveview = step(path, "liveview")

    expect(Mock, :complete, fn _ ->
      # the step goes away while the call is in flight (a replan)
      Uform.Repo.delete_all(from s in Uform.Paths.PathStep, where: s.id == ^liveview.id)
      {:ok, LLMFixtures.response(:transfer_notes)}
    end)

    assert {:ok, %Result{status: :ai, value: %TransferNotes{}}} =
             Coach.transfer_notes(scope, liveview.id)

    assert {:error, :not_found} = Paths.get_step(scope, liveview.id)
  end

  test "a failure with stored notes is :cached with the reason", %{scope: scope, path: path} do
    liveview = step(path, "liveview")
    expect(Mock, :complete, fn _ -> {:ok, LLMFixtures.response(:transfer_notes)} end)
    {:ok, %Result{value: notes}} = Coach.transfer_notes(scope, liveview.id)

    expect(Mock, :complete, fn _ -> LLMFixtures.error(:overloaded) end)

    assert {:ok, %Result{status: :cached, reason: :overloaded, value: ^notes}} =
             Coach.transfer_notes(scope, liveview.id)
  end

  test "a failure without notes is the standard notes, not repeating the step's own note", %{
    scope: scope,
    path: path
  } do
    liveview = step(path, "liveview")
    expect(Mock, :complete, fn _ -> LLMFixtures.error(:timeout) end)

    assert {:ok, %Result{status: :fallback, reason: :timeout, value: notes}} =
             Coach.transfer_notes(scope, liveview.id)

    # the React affinity is already the step's transfer note, so it isn't repeated
    assert liveview.transfer_note =~ ~r/\S/
    assert notes.carries_over == []
    assert notes.adjust.action == :keep
    assert notes.micro_task =~ "Spend 20 minutes"
    assert notes.doc_links == []
    assert {:ok, %{coach: nil}} = Paths.get_step(scope, liveview.id)
  end

  test "standard notes carry over the affinity when the step doesn't already say it", %{
    scope: scope,
    path: path
  } do
    liveview = %{step(path, "liveview") | transfer_note: nil}
    graph = Uform.Profiles.graph(scope)

    notes = Fallback.transfer_notes(liveview, graph, Paths.known_levels(scope))

    assert [%{from: "reactjs", note: note} | _] = notes.carries_over
    assert note =~ ~r/\S/
    assert notes.micro_task =~ "Spend 20 minutes"
  end

  test "a profile with no active goal still asks, naming no goal", %{scope: scope, path: path} do
    liveview = step(path, "liveview")
    Uform.Repo.update_all(Uform.Profiles.Goal, set: [active: false])

    expect(Mock, :complete, fn %Request{prompt: prompt} ->
      assert prompt =~ "<goal>your goal</goal>"
      {:ok, LLMFixtures.response(:transfer_notes)}
    end)

    assert {:ok, %Result{status: :ai}} = Coach.transfer_notes(scope, liveview.id)
  end

  test "a stranger's step id is not_found with no call", %{path: path} do
    other = Scope.for_user(user_fixture())
    expect(Mock, :complete, 0, fn _ -> flunk("no call expected") end)

    assert Coach.transfer_notes(other, hd(path.steps).id) == {:error, :not_found}

    assert Coach.transfer_notes_fallback(other, hd(path.steps).id, :timeout) ==
             {:error, :not_found}
  end

  test "known skills include a step the learner finished", %{scope: scope, path: path} do
    elixir = step(path, "elixir")
    liveview = step(path, "liveview")
    test_pid = self()

    stub(Mock, :complete, fn %Request{} = request ->
      send(test_pid, {:schema, request.schema})
      {:ok, LLMFixtures.response(:transfer_notes)}
    end)

    {:ok, _} = Coach.transfer_notes(scope, liveview.id)
    assert_received {:schema, before}
    from = before["properties"]["carries_over"]["items"]["properties"]["from"]["enum"]
    refute "elixir" in from

    {:ok, _} = Paths.complete_step(scope, elixir.id)
    {:ok, _} = Coach.transfer_notes(scope, liveview.id)
    assert_received {:schema, later}
    from = later["properties"]["carries_over"]["items"]["properties"]["from"]["enum"]
    assert "elixir" in from
    assert "reactjs" in from
  end

  test "cached_notes/1 reads a step's stored notes, or nil", %{scope: scope, path: path} do
    liveview = step(path, "liveview")
    assert Coach.cached_notes(liveview) == nil

    expect(Mock, :complete, fn _ -> {:ok, LLMFixtures.response(:transfer_notes)} end)
    {:ok, %Result{value: notes}} = Coach.transfer_notes(scope, liveview.id)
    {:ok, stored} = Paths.get_step(scope, liveview.id)

    assert %Result{status: :cached, value: ^notes, reason: nil, model: "claude-opus-5-5"} =
             Coach.cached_notes(stored)
  end

  test "transfer_notes_fallback/3 gives cached or standard notes without a call", %{
    scope: scope,
    path: path
  } do
    liveview = step(path, "liveview")

    assert {:ok, %Result{status: :fallback, reason: :unavailable}} =
             Coach.transfer_notes_fallback(scope, liveview.id, :unavailable)

    expect(Mock, :complete, fn _ -> {:ok, LLMFixtures.response(:transfer_notes)} end)
    {:ok, _} = Coach.transfer_notes(scope, liveview.id)

    assert {:ok, %Result{status: :cached, reason: :unavailable}} =
             Coach.transfer_notes_fallback(scope, liveview.id, :unavailable)
  end

  test "the transfer_notes prompt lists already_said", %{scope: scope, path: path} do
    liveview = step(path, "liveview")
    assert liveview.transfer_note =~ ~r/\S/

    expect(Mock, :complete, fn %Request{prompt: prompt, system: system} ->
      assert prompt =~ "<already_said>\n#{liveview.transfer_note}"
      assert system =~ "Don't repeat anything in <already_said>"
      {:ok, LLMFixtures.response(:transfer_notes)}
    end)

    assert {:ok, %Result{status: :ai}} = Coach.transfer_notes(scope, liveview.id)
  end
end
