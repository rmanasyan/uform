defmodule Uform.Demo do
  @moduledoc """
  Seeds a user's account with the demo persona Alex (a frontend developer
  heading for Elixir backend work) and some progress already made, so the
  first screen of the demo is a living path rather than an empty form.

  Used by `POST /demo` for guests and by `priv/repo/seeds.exs` for the dev
  user.
  """

  import Ecto.Query, only: [from: 2]

  alias Uform.Accounts.Scope
  alias Uform.Demo.Personas
  alias Uform.Paths
  alias Uform.Paths.{LearningPath, PathStep}
  alias Uform.Planning
  alias Uform.Planning.Outcome
  alias Uform.Profiles
  alias Uform.Repo
  alias Uform.Skills.{Catalog, Graph}

  @doc """
  Creates a guest and seeds it with persona Alex as of `today`. Shared by
  `POST /demo` and the dev-only sign-in route.
  """
  @spec start(Date.t()) :: {:ok, Uform.Accounts.User.t()} | {:error, term()}
  def start(%Date{} = today) do
    with {:ok, guest} <- Uform.Accounts.create_guest(),
         {:ok, _path} <- seed(Scope.for_user(guest), today) do
      {:ok, guest}
    end
  end

  @doc """
  Builds Alex's profile, sets the goal from the persona's template and
  generates the path as of `today`. Then it marks the first two steps done
  (`done_at` three and two days before `today`), logs three 20-minute
  sessions on the third step and a missed day yesterday.
  """
  @spec seed(Scope.t(), Date.t()) :: {:ok, LearningPath.t()} | {:error, term()}
  def seed(%Scope{} = scope, %Date{} = today) do
    alex = Personas.alex()

    with {:ok, _profile} <- Profiles.save_profile(scope, profile_attrs(alex)),
         {:ok, _goal} <- Profiles.set_goal_from_template(scope, alex.goal_template),
         {:ok, path} <- Paths.generate(scope, today) do
      add_progress(scope, path, today)
    end
  end

  @doc """
  Alex's plan from the pure planner (`Uform.Planning.build/1`) as of
  `today`: the steps, order and estimates `seed/2` stores, before any
  progress, with no database. The landing page draws its hero and panels
  from it, so they can't drift from the demo.

  `excluded` drops goal skills by key, as removing a skill on the Gaps
  screen does: the page shows what dropping one would change.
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
          %{"skill_key" => key, "level" => level, "years" => 1}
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
