defmodule Uform.Paths do
  @moduledoc """
  Versioned learning paths, scoped to a user.

  `generate/2` plans from the profile (`Uform.Profiles.planning_input/2`) and
  stores the result as the profile's active `LearningPath`. When one exists,
  its settled steps (done, or skipped by the learner) are carried into the
  new version (done ones keep `done_at`), the old version is marked
  `:superseded`, and the diff between the old and new pending steps is
  stored on the new path. Settled steps are immutable: the new plan is built
  from levels that already include them. Only the settled steps of the
  goal's own field carry over: a skill map's goal (source `:pack`) carries
  only those of its own skills, and any other goal carries every catalog
  step but a custom skill's only when it names the skill (one the learner
  added, say), so a skill map's steps stay behind. Steps that don't carry
  over leave the path (the diff lists them as removed) and stay in the old
  version.

  Study time is logged with `log_session/4` and `log_missed/2`. Schedules are
  never stored: `progress/2` recomputes them on every read from the remaining
  minutes and `today`, so a missed day pushes the finish date out.

  ## Remaining minutes and lineage

  A pending step's remaining minutes are `max(est_minutes - logged, 0)`.
  `logged` is the sum of the profile's `:done` sessions, across every path
  version, for the step's `skill_key`, counting only sessions whose recorded
  `to_level` is above the highest level a settled (done or skipped) step of
  that skill already reached. Partial progress therefore follows the skill
  through replans, while time spent on a finished step (Elixir 0 to 3) is not
  charged against the step that raises it further (Elixir 3 to 4).

  Every function takes a `Uform.Accounts.Scope` first and only touches that
  user's rows. Changes broadcast `{:path_changed, path_id}` on
  `"user:<id>:paths"`; see `subscribe/1`.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Uform.Accounts.Scope
  alias Uform.Paths.{LearningPath, PathStep, Progress, StudySession}
  alias Uform.Planning
  alias Uform.Planning.{Diff, Replanner, Scheduler, Step}
  alias Uform.Profiles
  alias Uform.Profiles.Goal
  alias Uform.Repo
  alias Uform.Skills.Pack

  ## Subscriptions

  @doc "Subscribes the caller to `{:path_changed, path_id}` messages for this user."
  @spec subscribe(Scope.t()) :: :ok | {:error, term()}
  def subscribe(%Scope{user: user}), do: Phoenix.PubSub.subscribe(Uform.PubSub, topic(user.id))

  defp topic(user_id), do: "user:#{user_id}:paths"

  defp broadcast({:ok, _} = result, %Scope{user: user}, path_id) do
    Phoenix.PubSub.broadcast(Uform.PubSub, topic(user.id), {:path_changed, path_id})
    result
  end

  defp broadcast(other, _scope, _path_id), do: other

  ## Reading

  @doc "The active path with its steps ordered by position (skipped steps last), or `nil`."
  @spec active_path(Scope.t()) :: LearningPath.t() | nil
  def active_path(%Scope{user: user}) do
    steps = from s in PathStep, order_by: [asc: s.position, asc: s.skill_key]

    Repo.one(
      from p in LearningPath,
        join: pr in assoc(p, :profile),
        where: pr.user_id == ^user.id and p.status == :active,
        preload: [steps: ^steps]
    )
  end

  @doc "A step of the active path, whatever its status. Another user's step is `:not_found`."
  @spec get_step(Scope.t(), Ecto.UUID.t()) :: {:ok, PathStep.t()} | {:error, :not_found}
  def get_step(%Scope{} = scope, step_id),
    do: fetch_step(scope, step_id, [:pending, :done, :skipped])

  @doc """
  Merges `attrs` (string keys, JSON-safe) into the top level of a step's
  `coach` map. Notes are not a plan change, so nothing is broadcast.

  One `UPDATE`, scoped like `get_step/2`, that merges in SQL: there is no
  separate read, so a key another writer sets meanwhile (`put_step_coach_in/4`)
  is never written back over.
  """
  @spec put_step_coach(Scope.t(), Ecto.UUID.t(), map()) ::
          {:ok, PathStep.t()} | {:error, :not_found}
  def put_step_coach(%Scope{user: user}, step_id, %{} = attrs) do
    json = Jason.encode!(attrs)

    with {:ok, id} <- step_uuid(step_id) do
      id
      |> coach_step(user.id)
      |> update([s],
        set: [coach: fragment("coalesce(?, '{}'::jsonb) || ?::text::jsonb", s.coach, ^json)]
      )
      |> update_one()
    end
  end

  @doc """
  Atomically sets one nested value of a step's `coach` map, so two coach
  answers that land at the same moment cannot overwrite each other.

  `path` is `[top]` (replaces `coach[top]`) or `[top, key]` (sets
  `coach[top][key]`, keeping its siblings; a `coach[top]` that isn't an
  object, JSON null included, starts over as one). `value` is any JSON-safe
  term. One `UPDATE`, scoped like `get_step/2`; nothing is broadcast. The
  merge happens in SQL in one statement, so concurrent writers to different
  keys never lose each other's keys.
  """
  @spec put_step_coach_in(Scope.t(), Ecto.UUID.t(), [String.t()], term()) ::
          {:ok, PathStep.t()} | {:error, :not_found}
  def put_step_coach_in(%Scope{user: user}, step_id, path, value)
      when length(path) in [1, 2] do
    with {:ok, id} <- step_uuid(step_id) do
      id |> coach_write(user.id, path, Jason.encode!(value)) |> update_one()
    end
  end

  @doc """
  `put_step_coach_in/4` for `[top, key]`, written only while `coach[top]`
  has no `key`: the check and the write are one `UPDATE`, so of two writers
  racing for the same key exactly one lands. A key already set is
  `{:error, :exists}` (the stored value stays).
  """
  @spec put_new_step_coach_in(Scope.t(), Ecto.UUID.t(), [String.t()], term()) ::
          {:ok, PathStep.t()} | {:error, :exists | :not_found}
  def put_new_step_coach_in(%Scope{user: user} = scope, step_id, [top, key] = path, value) do
    with {:ok, id} <- step_uuid(step_id) do
      # jsonb_exists/2 is the `?` operator, which a fragment can't spell
      id
      |> coach_write(user.id, path, Jason.encode!(value))
      |> where(
        [s],
        not fragment(
          "jsonb_exists(coalesce(? -> ?::text, '{}'::jsonb), ?::text)",
          s.coach,
          ^top,
          ^key
        )
      )
      |> update_one()
      |> case do
        {:ok, step} -> {:ok, step}
        {:error, :not_found} -> exists_or_not_found(scope, id)
      end
    end
  end

  # Nothing written: the step is there (so the key was set) or it isn't.
  defp exists_or_not_found(scope, id) do
    with {:ok, _step} <- get_step(scope, id), do: {:error, :exists}
  end

  defp step_uuid(step_id) do
    case Ecto.UUID.cast(step_id) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :not_found}
    end
  end

  # A step of the user's active path, any status (as `get_step/2` scopes it).
  defp coach_step(id, user_id) do
    from s in PathStep,
      join: p in assoc(s, :path),
      join: pr in assoc(p, :profile),
      where: s.id == ^id and pr.user_id == ^user_id and p.status == :active,
      select: s
  end

  defp update_one(query) do
    case Repo.update_all(query, []) do
      {1, [step]} -> {:ok, step}
      {0, []} -> {:error, :not_found}
    end
  end

  defp coach_write(id, user_id, path, json) do
    base = coach_step(id, user_id)

    case path do
      [top] ->
        update(base, [s],
          set: [
            coach:
              fragment(
                "jsonb_set(coalesce(?, '{}'::jsonb), ARRAY[?::text], ?::text::jsonb)",
                s.coach,
                ^top,
                ^json
              )
          ]
        )

      [top, key] ->
        update(base, [s],
          set: [
            coach:
              fragment(
                """
                jsonb_set(coalesce(?, '{}'::jsonb), ARRAY[?::text],
                  CASE WHEN jsonb_typeof(? -> ?::text) = 'object' THEN ? -> ?::text ELSE '{}'::jsonb END
                  || jsonb_build_object(?::text, ?::text::jsonb))
                """,
                s.coach,
                ^top,
                s.coach,
                ^top,
                s.coach,
                ^top,
                ^key,
                ^json
              )
          ]
        )
    end
  end

  @doc "One version of the user's paths, whatever its status. Another user's version is `:not_found`."
  @spec get_version(Scope.t(), Ecto.UUID.t()) :: {:ok, LearningPath.t()} | {:error, :not_found}
  def get_version(%Scope{user: user}, path_id) do
    with {:ok, id} <- Ecto.UUID.cast(path_id),
         %LearningPath{} = path <-
           Repo.one(
             from p in LearningPath,
               join: pr in assoc(p, :profile),
               where: p.id == ^id and pr.user_id == ^user.id
           ) do
      {:ok, path}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Merges `attrs` (string keys, JSON-safe) into a version's `coach` map. An
  explanation is not a plan change, so nothing is broadcast.
  """
  @spec put_path_coach(Scope.t(), Ecto.UUID.t(), map()) ::
          {:ok, LearningPath.t()} | {:error, :not_found}
  def put_path_coach(%Scope{} = scope, path_id, %{} = attrs) do
    with {:ok, path} <- get_version(scope, path_id) do
      path
      |> Ecto.Changeset.change(coach: Map.merge(path.coach || %{}, attrs))
      |> Repo.update()
    end
  end

  @doc """
  What the learner knows now: the profile's levels raised by the active path's
  settled steps, keeping skills at level 1 or more. Empty without a profile.
  """
  @spec known_levels(Scope.t()) :: %{String.t() => 1..4}
  def known_levels(%Scope{} = scope) do
    case Profiles.get_profile(scope) do
      nil ->
        %{}

      profile ->
        profile.skills
        |> Map.new(&{&1.skill_key, &1.level})
        |> raise_levels(settled_steps(active_path(scope)))
        |> Map.filter(fn {_key, level} -> level >= 1 end)
    end
  end

  @doc """
  The user's path versions, newest first, without their steps: each has its
  `version`, `status`, `diff` (nil for version 1) and `inserted_at`, for a
  version history.
  """
  @spec list_versions(Scope.t()) :: [LearningPath.t()]
  def list_versions(%Scope{user: user}) do
    Repo.all(
      from p in LearningPath,
        join: pr in assoc(p, :profile),
        where: pr.user_id == ^user.id,
        order_by: [desc: p.version]
    )
  end

  ## Generating

  @doc """
  What `generate/2` would plan from `today`, without saving anything: the
  gap analysis, plan and schedules built from the profile's levels raised by
  the active path's settled steps (done, or skipped by the learner), or from
  the profile's own levels when there is no path yet (only the settled
  steps of the goal's own field count, see `generate/2`). The gap analysis
  therefore agrees with the active path.
  """
  @spec preview(Scope.t(), Date.t()) ::
          {:ok, Planning.Outcome.t()}
          | {:error, :no_profile | :no_goal | {:cycle, [String.t()]}}
  def preview(%Scope{} = scope, %Date{} = today) do
    with {:ok, %{outcome: outcome}} <- plan(scope, active_path(scope), today) do
      {:ok, outcome}
    end
  end

  @doc """
  Plans the user's active goal from `today` and stores it as the active path.

  The first call creates version 1. Later calls supersede the active version:
  its settled steps are kept (done ones with `done_at`), the plan is built
  from levels raised to those steps' targets (as `preview/2` shows it), coach
  notes follow their step (same skill, `from_level` and `to_level`), and the
  new path stores a JSON-safe `diff`:
  `%{"added" => [%{"key", "to"}], "removed" => ..., "moved" => ...,
  "delta_minutes" => n, "delta_finish_days" => n | nil,
  "budget_changed" => boolean}`. A `"removed"` entry for a step that was
  done in the old version, which only a change of field drops, also has
  `"was" => "done"`; diffs stored before it existed never dropped one.
  `finish_on` and `total_minutes` come from the schedule at the profile's
  pace.

  The deltas compare what is left to study in each version (logged time
  applied to both, see the module doc), both scheduled from `today` with the
  current availability. Neither time passing between the two versions nor a
  change of availability shows up in them; only what the replan changed in
  the steps does. `"budget_changed"` says whether the availability differs
  from the old version's `budget_snapshot`. Diffs stored before it existed
  have no `"budget_changed"` key.

  When nothing changed (same goal, same budget snapshot and the same planned
  rows, a step that no longer requires a settled step counting as the same),
  the active path is returned as it is and nothing is written.
  """
  @spec generate(Scope.t(), Date.t()) ::
          {:ok, LearningPath.t()}
          | {:error, :no_profile | :no_goal | {:cycle, [String.t()]} | Ecto.Changeset.t()}
  def generate(%Scope{} = scope, %Date{} = today) do
    old = active_path(scope)

    with {:ok, %{input: input, outcome: outcome, settled: settled, profile: profile}} <-
           plan(scope, old, today) do
      plan = Replanner.rebase(settled, outcome.plan)
      steps = step_changesets(old, plan, outcome.plan.skipped)
      budget = LearningPath.budget_snapshot(input.availability)

      if unchanged?(old, profile.active_goal.id, budget, steps) do
        {:ok, old}
      else
        attrs = %{
          version: if(old, do: old.version + 1, else: 1),
          total_minutes: plan.total_minutes,
          finish_on: finish_on(outcome.paces, input.availability.pace),
          budget_snapshot: budget,
          diff: old && encode_diff(old, plan, input.availability, budget, today)
        }

        persist(scope, old, profile, attrs, steps)
      end
    end
  end

  # The planning input with levels raised by the settled steps of `old` the
  # goal keeps, and its outcome.
  defp plan(scope, old, today) do
    with {:ok, input} <- Profiles.planning_input(scope, today),
         profile = Profiles.get_profile(scope),
         settled = old |> settled_steps() |> kept_by(profile.active_goal, input),
         input = %{input | levels: raise_levels(input.levels, settled)},
         {:ok, outcome} <- Planning.build(input) do
      {:ok, %{input: input, outcome: outcome, settled: settled, profile: profile}}
    end
  end

  defp settled_steps(nil), do: []

  defp settled_steps(%LearningPath{steps: steps}) do
    for ps <- steps, PathStep.settled?(ps), do: PathStep.to_step(ps, 0)
  end

  # A goal keeps the settled steps of its own field: those of the skills it
  # names (its targets, and any the learner left out of it), and for any
  # goal but a skill map's every catalog step too (C4). So done software
  # steps neither join another field's path nor raise its levels, and a
  # skill map's custom steps (`Pack.custom_key?/1`) don't follow a software
  # goal, while one the learner added to that goal does.
  defp kept_by(settled, %Goal{source: :pack}, input) do
    keys = own_keys(input)
    Enum.filter(settled, &MapSet.member?(keys, &1.key))
  end

  defp kept_by(settled, %Goal{}, input) do
    keys = own_keys(input)
    Enum.reject(settled, &(Pack.custom_key?(&1.key) and not MapSet.member?(keys, &1.key)))
  end

  defp own_keys(input), do: input.targets |> MapSet.new(& &1.key) |> MapSet.union(input.excluded)

  # The new plan starts where the settled steps ended.
  defp raise_levels(levels, settled) do
    Enum.reduce(settled, levels, fn %Step{key: key, to: to}, acc ->
      Map.update(acc, key, to, &max(&1, to))
    end)
  end

  defp finish_on(paces, pace) do
    case Map.fetch!(paces, pace) do
      {:ok, schedule} -> schedule.finish_on
      {:error, :no_study_time} -> nil
    end
  end

  # Both sides are the remaining work, scheduled from the same `today` with
  # the same (current) availability. The new plan carries the old version's
  # settled steps, so the same logged minutes (and settled-step ceilings)
  # apply to both. A settled step the new plan didn't carry (a goal keeps
  # only its own field's) is removed too; it counts no minutes, and a done
  # one is marked `"was" => "done"`.
  defp encode_diff(old, plan, availability, budget, today) do
    logged = logged_minutes(old)
    carried = MapSet.new(plan.steps, &Step.id/1)

    old_pending =
      for %PathStep{status: :pending} = ps <- old.steps,
          do: PathStep.to_step(ps, logged_for(logged, ps.skill_key))

    dropped =
      for ps <- old.steps,
          PathStep.settled?(ps),
          step = PathStep.to_step(ps, 0),
          not MapSet.member?(carried, Step.id(step)),
          do: step

    new_pending =
      for %Step{status: :pending} = step <- plan.steps,
          do: %{step | minutes: max(step.minutes - logged_for(logged, step.key), 0)}

    (dropped ++ old_pending)
    |> Replanner.diff(
      new_pending,
      finish_from(old_pending, availability, today),
      finish_from(new_pending, availability, today)
    )
    |> diff_to_map()
    |> Map.update!("removed", &mark_done(&1, dropped))
    |> Map.put("budget_changed", old.budget_snapshot != budget)
  end

  defp mark_done(removed, dropped) do
    done = for %Step{status: :done} = step <- dropped, into: MapSet.new(), do: Step.id(step)

    Enum.map(removed, fn %{"key" => key, "to" => to} = entry ->
      if MapSet.member?(done, {key, to}), do: Map.put(entry, "was", "done"), else: entry
    end)
  end

  @doc """
  A `Uform.Planning.Diff` as the JSON-safe map a path stores in `diff`
  (without `"budget_changed"`, which only a stored replan knows):
  `%{"added" => [%{"key", "to"}], "removed" => ..., "moved" => ...,
  "delta_minutes" => n, "delta_finish_days" => n | nil}`.
  """
  @spec diff_to_map(Diff.t()) :: %{String.t() => term()}
  def diff_to_map(%Diff{} = diff) do
    %{
      "added" => encode_ids(diff.added),
      "removed" => encode_ids(diff.removed),
      "moved" => encode_ids(diff.moved),
      "delta_minutes" => diff.delta_minutes,
      "delta_finish_days" => diff.delta_finish_days
    }
  end

  defp encode_ids(ids), do: Enum.map(ids, fn {key, to} -> %{"key" => key, "to" => to} end)

  defp finish_from(steps, availability, today) do
    case Scheduler.schedule(steps, availability, today) do
      {:ok, schedule} -> schedule.finish_on
      {:error, :no_study_time} -> nil
    end
  end

  # Rows of the new version. A done step keeps its `done_at`, and every step
  # keeps the coach notes of the old row (pending or settled) with the same
  # skill and levels.
  defp step_changesets(old, plan, skipped) do
    carried = carried_rows(old)
    now = DateTime.utc_now(:second)
    skipped = Enum.map(skipped, &%{&1 | status: :skipped, position: nil})

    Enum.map(plan.steps ++ skipped, fn step ->
      row = Map.get(carried, {step.key, step.from, step.to})

      PathStep.changeset(step,
        done_at: if(step.status == :done, do: (row && row.done_at) || now),
        coach: row && row.coach
      )
    end)
  end

  defp carried_rows(nil), do: %{}

  defp carried_rows(%LearningPath{steps: steps}) do
    for ps <- steps, ps.status == :pending or PathStep.settled?(ps), into: %{} do
      {{ps.skill_key, ps.from_level, ps.to_level}, ps}
    end
  end

  defp unchanged?(nil, _goal_id, _budget, _steps), do: false

  defp unchanged?(%LearningPath{} = old, goal_id, budget, steps) do
    old.goal_id == goal_id and old.budget_snapshot == budget and
      plan_rows(old.steps) == plan_rows(Enum.map(steps, &Ecto.Changeset.apply_changes/1))
  end

  # Planned from a settled step's target, a step no longer requires it (Ecto
  # after a done SQL step); that alone is no change, so each version's rows
  # are compared requiring only the skills it still has pending.
  defp plan_rows(path_steps) do
    pending =
      for %PathStep{status: :pending} = ps <- path_steps, into: MapSet.new(), do: ps.skill_key

    path_steps
    |> Enum.map(fn ps ->
      ps
      |> PathStep.plan_fields()
      |> Map.update!(:requires, &Enum.filter(&1, fn key -> key in pending end))
    end)
    |> Enum.sort()
  end

  defp persist(scope, old, profile, attrs, steps) do
    path =
      %LearningPath{profile_id: profile.id, goal_id: profile.active_goal.id}
      |> LearningPath.changeset(attrs)
      |> Ecto.Changeset.put_assoc(:steps, steps)

    Multi.new()
    |> supersede(old)
    |> Multi.insert(:path, path)
    |> Repo.transact()
    |> case do
      {:ok, %{path: path}} -> broadcast({:ok, active_path(scope)}, scope, path.id)
      {:error, _step, changeset, _changes} -> {:error, changeset}
    end
  end

  defp supersede(multi, nil), do: multi

  defp supersede(multi, %LearningPath{} = old),
    do: Multi.update(multi, :supersede, Ecto.Changeset.change(old, status: :superseded))

  ## Progress logging

  @doc "Marks a pending step of the active path done now. Idempotent for done steps."
  @spec complete_step(Scope.t(), Ecto.UUID.t()) :: {:ok, PathStep.t()} | {:error, :not_found}
  def complete_step(%Scope{} = scope, step_id) do
    with {:ok, step} <- fetch_step(scope, step_id, [:pending, :done]) do
      if step.status == :done do
        {:ok, step}
      else
        step
        |> Ecto.Changeset.change(status: :done, done_at: DateTime.utc_now(:second))
        |> Repo.update()
        |> broadcast(scope, step.path_id)
      end
    end
  end

  @doc """
  Skips a pending step of the active path, for a step the learner already
  knows or does not need. The step keeps its position and counts as
  satisfied: it leaves `next_step`, the remaining minutes and the step count
  of `progress/2`, and like a done step it carries into new versions instead
  of being planned again (see `generate/2`). Idempotent for skipped steps.
  """
  @spec skip_step(Scope.t(), Ecto.UUID.t()) :: {:ok, PathStep.t()} | {:error, :not_found}
  def skip_step(%Scope{} = scope, step_id) do
    with {:ok, step} <- fetch_step(scope, step_id, [:pending, :skipped]) do
      if step.status == :skipped do
        {:ok, step}
      else
        step
        |> Ecto.Changeset.change(status: :skipped)
        |> Repo.update()
        |> broadcast(scope, step.path_id)
      end
    end
  end

  @doc """
  Undoes `complete_step/2` or `skip_step/2`: puts a done step, or a step the
  learner skipped, of the active path back to `:pending` (clearing
  `done_at`), so it counts as remaining work again in `progress/2`. A pending
  step is returned unchanged. A step the planner skipped (no position), a
  step of a superseded version and another user's step are `:not_found`.
  """
  @spec reopen_step(Scope.t(), Ecto.UUID.t()) :: {:ok, PathStep.t()} | {:error, :not_found}
  def reopen_step(%Scope{} = scope, step_id) do
    with {:ok, step} <- fetch_step(scope, step_id, [:pending, :done, :skipped]) do
      cond do
        step.status == :pending ->
          {:ok, step}

        PathStep.settled?(step) ->
          step
          |> Ecto.Changeset.change(status: :pending, done_at: nil)
          |> Repo.update()
          |> broadcast(scope, step.path_id)

        true ->
          {:error, :not_found}
      end
    end
  end

  @doc """
  Records `minutes` of done study on a pending step of the active path.
  Returns `{:error, :not_found}` for any other step, and a changeset error
  unless `minutes` is between 1 and `StudySession.max_minutes/0` (600).
  """
  @spec log_session(Scope.t(), Ecto.UUID.t(), pos_integer(), Date.t()) ::
          {:ok, StudySession.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def log_session(%Scope{} = scope, step_id, minutes, %Date{} = on_date) do
    with {:ok, step} <- fetch_step(scope, step_id, [:pending]) do
      attrs = %{
        skill_key: step.skill_key,
        to_level: step.to_level,
        on_date: on_date,
        minutes: minutes,
        status: :done
      }

      %StudySession{path_id: step.path_id, step_id: step.id}
      |> StudySession.changeset(attrs)
      |> Repo.insert()
      |> broadcast(scope, step.path_id)
    end
  end

  @doc """
  Records a missed study day on the active path. Idempotent per profile and
  date: a day already recorded, on any version of the path, returns that
  session. A unique index on missed days per path backs this up against
  concurrent requests (the insert upserts onto it).
  """
  @spec log_missed(Scope.t(), Date.t()) :: {:ok, StudySession.t()} | {:error, :no_path}
  def log_missed(%Scope{} = scope, %Date{} = on_date) do
    case active_path(scope) do
      nil -> {:error, :no_path}
      path -> record_missed(scope, path, on_date)
    end
  end

  defp record_missed(scope, path, on_date) do
    missed_on =
      from s in StudySession,
        join: p in LearningPath,
        on: p.id == s.path_id,
        where: p.profile_id == ^path.profile_id and s.status == :missed and s.on_date == ^on_date,
        limit: 1

    case Repo.one(missed_on) do
      %StudySession{} = missed ->
        {:ok, missed}

      nil ->
        %StudySession{path_id: path.id}
        |> StudySession.changeset(%{on_date: on_date, minutes: 0, status: :missed})
        |> Repo.insert(
          on_conflict: {:replace, [:updated_at]},
          conflict_target: {:unsafe_fragment, "(path_id, on_date) WHERE status = 'missed'"},
          returning: true
        )
        |> broadcast(scope, path.id)
    end
  end

  @doc """
  Whether `on_date` is recorded as a missed day on the user's path, on any
  version (as `log_missed/2` records it once per date).
  """
  @spec missed_on?(Scope.t(), Date.t()) :: boolean()
  def missed_on?(%Scope{user: user}, %Date{} = on_date) do
    Repo.exists?(
      from s in StudySession,
        join: p in LearningPath,
        on: p.id == s.path_id,
        join: pr in assoc(p, :profile),
        where: pr.user_id == ^user.id and s.status == :missed and s.on_date == ^on_date
    )
  end

  defp fetch_step(%Scope{user: user}, step_id, statuses) do
    with {:ok, id} <- Ecto.UUID.cast(step_id),
         %PathStep{} = step <-
           Repo.one(
             from s in PathStep,
               join: p in assoc(s, :path),
               join: pr in assoc(p, :profile),
               where:
                 s.id == ^id and pr.user_id == ^user.id and p.status == :active and
                   s.status in ^statuses
           ) do
      {:ok, step}
    else
      _ -> {:error, :not_found}
    end
  end

  ## Progress

  @doc """
  Progress on the active path as of `today`. Schedules at every pace are
  recomputed from the remaining minutes (see the module doc) starting at
  `today`, so they are never stale.

  Returns `{:error, :no_profile}` without a profile, `{:error, :no_goal}`
  when the profile has no active goal, and `{:error, :no_path}` when the goal
  has not been planned yet.
  """
  @spec progress(Scope.t(), Date.t()) ::
          {:ok, Progress.t()} | {:error, :no_profile | :no_goal | :no_path}
  def progress(%Scope{} = scope, %Date{} = today) do
    with %{} = profile <- Profiles.get_profile(scope) || {:error, :no_profile},
         %{} <- profile.active_goal || {:error, :no_goal},
         %LearningPath{} = path <- active_path(scope) || {:error, :no_path} do
      logged = logged_minutes(path)

      pending =
        for %PathStep{status: :pending} = ps <- path.steps,
            do: {ps.id, PathStep.to_step(ps, logged_for(logged, ps.skill_key))}

      scheduled = Enum.map(pending, &elem(&1, 1))

      availability = %Planning.Availability{
        weekly_minutes: profile.weekly_minutes,
        session_minutes: profile.session_minutes,
        study_days: profile.study_days,
        pace: profile.pace,
        deadline: profile.deadline
      }

      {:ok,
       %Progress{
         path: path,
         next_step: Enum.find(path.steps, &(&1.status == :pending)),
         done_count: Enum.count(path.steps, &(&1.status == :done)),
         step_count: Enum.count(path.steps, &(&1.status != :skipped)),
         remaining_minutes: Step.pending_minutes(scheduled),
         paces: Scheduler.compare_paces(scheduled, availability, today),
         selected: profile.pace,
         missed_this_week: missed_this_week(path, today),
         logged_today: logged_on(path, today),
         step_remaining: Map.new(pending, fn {id, step} -> {id, step.minutes} end)
       }}
    end
  end

  # %{skill_key => [{to_level, minutes}]} over every version of the profile's
  # path; the done-step ceiling is applied per step in `logged_for/2`.
  defp logged_minutes(%LearningPath{} = path) do
    from(s in StudySession,
      join: p in LearningPath,
      on: p.id == s.path_id,
      where: p.profile_id == ^path.profile_id and s.status == :done,
      group_by: [s.skill_key, s.to_level],
      select: {s.skill_key, s.to_level, sum(s.minutes)}
    )
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0), fn {_, to, sum} -> {to || 0, sum} end)
    |> then(&{&1, settled_ceilings(path)})
  end

  defp settled_ceilings(path) do
    for s <- path.steps, PathStep.settled?(s), reduce: %{} do
      acc -> Map.update(acc, s.skill_key, s.to_level, &max(&1, s.to_level))
    end
  end

  defp logged_for({by_key, ceilings}, key) do
    ceiling = Map.get(ceilings, key, 0)

    by_key
    |> Map.get(key, [])
    |> Enum.filter(fn {to, _} -> to > ceiling end)
    |> Enum.sum_by(fn {_, sum} -> sum end)
  end

  # Minutes of done study on `on_date`, over every version of the path.
  defp logged_on(%LearningPath{profile_id: profile_id}, on_date) do
    Repo.one(
      from s in StudySession,
        join: p in LearningPath,
        on: p.id == s.path_id,
        where: p.profile_id == ^profile_id and s.status == :done and s.on_date == ^on_date,
        select: coalesce(sum(s.minutes), 0)
    )
  end

  # Distinct days, so a day recorded on two path versions counts once.
  defp missed_this_week(%LearningPath{profile_id: profile_id}, today) do
    monday = Date.beginning_of_week(today)
    sunday = Date.end_of_week(today)

    Repo.one(
      from s in StudySession,
        join: p in LearningPath,
        on: p.id == s.path_id,
        where:
          p.profile_id == ^profile_id and s.status == :missed and
            s.on_date >= ^monday and s.on_date <= ^sunday,
        select: count(s.on_date, :distinct)
    )
  end
end
