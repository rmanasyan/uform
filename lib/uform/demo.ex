defmodule Uform.Demo do
  @moduledoc """
  Seeds a user's account with the demo persona Alex (a frontend developer
  heading for Elixir backend work) and some progress already made, so the
  first screen of the demo is a living path rather than an empty form.

  Used by `POST /demo` for guests and by `priv/repo/seeds.exs` for the dev
  user. The landing page draws its hero and panels from `landing/1`, the same
  persona's plan without a database.
  """

  import Ecto.Query, only: [from: 2]

  alias Uform.Accounts.Scope
  alias Uform.Demo.Personas
  alias Uform.Paths
  alias Uform.Paths.{LearningPath, PathStep}
  alias Uform.Planning
  alias Uform.Planning.{Outcome, Plan, Replanner, Schedule, Scheduler, Step}
  alias Uform.Profiles
  alias Uform.Profiles.{CustomSkill, Profile}
  alias Uform.Repo
  alias Uform.Skills.{Catalog, Graph}

  # The landing hero's slice of Alex's path: a prerequisite chain (Phoenix
  # needs Elixir, Phoenix LiveView needs Phoenix) ending in the step that
  # React shortens the most, which opens to its transfer reading.
  @hero_keys ~w(elixir phoenix liveview)
  @lead_key "liveview"

  # The skill the landing page's "change course" panel drops, and the demo's
  # version 2 with it: optional for the goal, so dropping it is a change a
  # learner would really make.
  @dropped ["docker"]

  # The keys of a step's coach map that `Uform.Coach` writes from model
  # output: the transfer notes ("notes", with the "model" that wrote them),
  # the syllabus and the topic cards. A reset keeps only these: never the
  # learner's "answers" or any grade.
  @coach_keys ~w(notes model syllabus cards)

  @doc """
  Creates a guest and seeds it with persona Alex as of `today`, in one
  transaction: when any write fails, nothing is kept, so there is never a
  half-seeded guest. Shared by `POST /demo` and the dev-only sign-in route.
  """
  @spec start(Date.t()) :: {:ok, Uform.Accounts.User.t()} | {:error, term()}
  def start(%Date{} = today) do
    Repo.transact(fn ->
      with {:ok, guest} <- Uform.Accounts.create_guest(),
           {:ok, _path} <- seed(Scope.for_user(guest), today) do
        {:ok, guest}
      end
    end)
  end

  @doc """
  Builds Alex's profile, sets the goal from the persona's template and
  generates the path as of `today` (version 1, dated five days before
  `today`). Then Alex drops Docker, as the landing page's "change course"
  panel shows, and the replan is version 2 (dated four days before), whose
  stored diff is the panel's. On version 2 it marks the first two steps done
  (`done_at` three and two days before `today`), logs three 20-minute
  sessions on the third step and a missed day yesterday.
  """
  @spec seed(Scope.t(), Date.t()) :: {:ok, LearningPath.t()} | {:error, term()}
  def seed(%Scope{} = scope, %Date{} = today) do
    alex = Personas.alex()

    with {:ok, _profile} <- Profiles.save_profile(scope, profile_attrs(alex)),
         {:ok, _goal} <- Profiles.set_goal_from_template(scope, alex.goal_template),
         {:ok, first} <- Paths.generate(scope, today),
         {:ok, _dropped} <- Profiles.exclude_goal_skills(scope, @dropped),
         {:ok, path} <- Paths.generate(scope, today) do
      date_version(first, Date.add(today, -5))
      date_version(path, Date.add(today, -4))
      add_progress(scope, path, today)
    end
  end

  @doc """
  Puts a learner back to persona Alex as of `today`, whatever they changed:
  their profile (with its skills, goals, paths, steps and sessions) and
  custom skills are deleted and `seed/2` builds them again, in one
  transaction.

  With `keep_coach: true` (the default) the AI answers already written for
  the old active path (notes, syllabus and cards, never the learner's quiz
  answers) are carried onto the step with the same skill and levels, so a
  rehearsed demo needn't pay for them again. `keep_coach: false` starts
  every step blank. Returns the new active path and how many steps kept an
  answer.

  `llm_calls` is left untouched. A running server's open pages show the old
  data until they are reloaded.
  """
  @spec reset(Scope.t(), Date.t(), keyword()) ::
          {:ok, %{path: LearningPath.t(), kept_coach: non_neg_integer()}} | {:error, term()}
  def reset(%Scope{user: user} = scope, %Date{} = today, opts \\ []) do
    keep? = Keyword.get(opts, :keep_coach, true)

    Repo.transact(fn ->
      kept = if keep?, do: kept_coach(scope), else: %{}

      Repo.delete_all(from(p in Profile, where: p.user_id == ^user.id))
      Repo.delete_all(from(c in CustomSkill, where: c.user_id == ^user.id))

      with {:ok, path} <- seed(scope, today) do
        count = restore_coach(path, kept)
        {:ok, %{path: Paths.active_path(scope), kept_coach: count}}
      end
    end)
  end

  defp kept_coach(scope) do
    case Paths.active_path(scope) do
      nil ->
        %{}

      %LearningPath{steps: steps} ->
        for step <- steps,
            kept = Map.take(step.coach || %{}, @coach_keys),
            kept != %{},
            into: %{},
            do: {coach_key(step), kept}
    end
  end

  defp restore_coach(%LearningPath{id: path_id, steps: steps}, kept) do
    writes =
      for step <- steps, coach = Map.get(kept, coach_key(step)) do
        {step.id, coach}
      end

    Enum.each(writes, fn {step_id, coach} ->
      {1, _} =
        Repo.update_all(
          from(s in PathStep, where: s.id == ^step_id and s.path_id == ^path_id),
          set: [coach: coach]
        )
    end)

    length(writes)
  end

  defp coach_key(step), do: {step.skill_key, step.from_level, step.to_level}

  @doc """
  Alex's plan from the pure planner (`Uform.Planning.build/1`) as of
  `today`: the steps, order and estimates `seed/2` stores as version 1,
  with no database. The landing page draws its hero and panels from it, so
  they can't drift from the demo.

  `excluded` drops goal skills by key, as removing a skill on the Gaps
  screen does: the page shows what dropping one would change, and
  `plan(today, ["docker"])` is the version 2 `seed/2` stores.
  """
  @spec plan(Date.t(), [String.t()]) :: {:ok, Outcome.t()} | {:error, {:cycle, [String.t()]}}
  def plan(%Date{} = today, excluded \\ []) when is_list(excluded) do
    alex = Personas.alex()
    catalog = Catalog.dev()
    {:ok, template} = Catalog.goal_template(catalog, alex.goal_template)

    Planning.build(%{
      graph: Graph.new(catalog),
      levels: alex.levels,
      experience_years: alex.experience_years,
      targets: template.targets,
      availability: alex.availability,
      from: today,
      excluded: MapSet.new(excluded)
    })
  end

  @doc """
  What the landing page shows of Alex's plan as of `today`: `plan/1`, and
  the same plan with one optional skill dropped. Every figure and the order
  are the planner's, so the page can't drift from the demo.

    * `hero`: the path's total minutes and step count, its slice of steps in
      the planner's order (`{:step, step}` rows, with each run of steps left
      out between them as one `{:gap, steps}` row), the key of the step that
      opens to its transfer reading, and the first skipped step;
    * `transfers`: every step a known skill shortens, biggest saving first;
    * `goal` and `known`: the goal's title, and the skills the savings come
      from with Alex's levels (`{key, level}`, highest first);
    * `week`: the study days, the sessions a day and their length, the
      minutes a day and the finish date at Alex's pace, and `missed`: the
      next study day (`on`), the finish date when it is missed
      (`finish_on`) and how many days later that is (`shift_days`), as the
      planner reschedules a missed day;
    * `change`: the keys dropped and what dropping them changes, as the map
      a path stores (`Uform.Paths.diff_to_map/1`): the diff `seed/2` stores
      on version 2.
  """
  @spec landing(Date.t()) :: {:ok, map()} | {:error, {:cycle, [String.t()]}}
  def landing(%Date{} = today) do
    with {:ok, outcome} <- plan(today),
         {:ok, dropped} <- plan(today, @dropped) do
      {:ok, landing(outcome, dropped, today)}
    end
  end

  defp landing(%Outcome{plan: plan} = outcome, %Outcome{} = dropped, today) do
    alex = Personas.alex()
    {:ok, template} = Catalog.goal_template(Catalog.dev(), alex.goal_template)
    pace = alex.availability.pace
    schedule = schedule(outcome, pace)

    %{
      today: today,
      hero: %{
        total_minutes: plan.total_minutes,
        step_count: length(plan.steps),
        rows: hero_rows(plan.steps),
        lead: @lead_key,
        skipped: List.first(plan.skipped)
      },
      transfers:
        plan.steps |> Enum.filter(& &1.transfer_from) |> Enum.sort_by(& &1.discount, :desc),
      goal: template.title,
      known: known(plan, alex.levels),
      week: %{
        study_days: alex.availability.study_days,
        sessions: div(schedule.daily_minutes, alex.availability.session_minutes),
        session_minutes: alex.availability.session_minutes,
        daily_minutes: schedule.daily_minutes,
        finish_on: schedule.finish_on,
        missed: missed(plan, %{alex.availability | pace: pace}, schedule)
      },
      change: change(outcome, dropped, pace)
    }
  end

  # The hero's steps in path order, each run of steps between two of them as
  # one `{:gap, steps}` row. Steps before the first and after the last are
  # left out without a row: the total and the step count say so.
  defp hero_rows(steps) do
    steps
    |> Enum.drop_while(&(not hero_step?(&1)))
    |> Enum.reverse()
    |> Enum.drop_while(&(not hero_step?(&1)))
    |> Enum.reverse()
    |> Enum.chunk_by(&hero_step?/1)
    |> Enum.flat_map(fn [first | _] = run ->
      if hero_step?(first), do: Enum.map(run, &{:step, &1}), else: [{:gap, run}]
    end)
  end

  defp hero_step?(%Step{key: key}), do: key in @hero_keys

  # The skills the plan's savings come from, with Alex's levels, highest first.
  defp known(%Plan{} = plan, levels) do
    for(%Step{transfer_from: key} <- plan.steps ++ plan.skipped, key, uniq: true, do: key)
    |> Enum.map(&{&1, Map.get(levels, &1, 0)})
    |> Enum.sort_by(fn {_key, level} -> level end, :desc)
  end

  defp change(%Outcome{} = outcome, %Outcome{} = dropped, pace) do
    diff =
      Replanner.diff(
        outcome.plan.steps,
        dropped.plan.steps,
        schedule(outcome, pace).finish_on,
        schedule(dropped, pace).finish_on
      )

    %{dropped: for({key, _to} <- diff.removed, do: key), diff: Paths.diff_to_map(diff)}
  end

  # Missing the next study day: the plan starts again from the day after it,
  # as Today's "I missed yesterday" reschedules from today.
  defp missed(%Plan{steps: steps}, availability, %Schedule{sessions: [first | _]} = schedule) do
    {:ok, %Schedule{finish_on: finish_on}} =
      Scheduler.schedule(steps, availability, Date.add(first.date, 1))

    %{on: first.date, finish_on: finish_on, shift_days: Date.diff(finish_on, schedule.finish_on)}
  end

  defp missed(_plan, _availability, _schedule), do: nil

  defp schedule(%Outcome{paces: paces}, pace) do
    {:ok, %Schedule{} = schedule} = Map.fetch!(paces, pace)
    schedule
  end

  # A version's date on the Progress screen: the day Alex made it.
  defp date_version(%LearningPath{id: id}, on_date) do
    at = DateTime.new!(on_date, ~T[09:00:00], "Etc/UTC")
    Repo.update_all(from(p in LearningPath, where: p.id == ^id), set: [inserted_at: at])
  end

  defp profile_attrs(alex) do
    a = alex.availability

    %{
      "display_name" => alex.name,
      "experience_years" => alex.experience_years,
      "weekly_minutes" => a.weekly_minutes,
      "session_minutes" => a.session_minutes,
      "study_days" => a.study_days,
      "pace" => Atom.to_string(a.pace),
      "deadline" => Date.to_iso8601(a.deadline),
      "skills" =>
        for {key, level} <- alex.levels do
          %{"skill_key" => key, "level" => level, "years" => Map.fetch!(alex.years, key)}
        end
    }
  end

  defp add_progress(scope, path, today) do
    case Paths.active_path(scope).steps do
      [s1, s2, s3 | _] ->
        with {:ok, _} <- complete(scope, s1, Date.add(today, -3)),
             {:ok, _} <- complete(scope, s2, Date.add(today, -2)),
             :ok <- log_sessions(scope, s3, today),
             {:ok, _} <- Paths.log_missed(scope, Date.add(today, -1)) do
          {:ok, Paths.active_path(scope) || path}
        end

      _ ->
        {:ok, path}
    end
  end

  defp complete(scope, %PathStep{id: id}, on_date) do
    with {:ok, step} <- Paths.complete_step(scope, id) do
      done_at = DateTime.new!(on_date, ~T[18:00:00], "Etc/UTC")
      Repo.update_all(from(s in PathStep, where: s.id == ^id), set: [done_at: done_at])
      {:ok, step}
    end
  end

  defp log_sessions(scope, %PathStep{id: id}, today) do
    Enum.reduce_while(1..3, :ok, fn n, :ok ->
      case Paths.log_session(scope, id, 20, Date.add(today, -n - 1)) do
        {:ok, _} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end
end
