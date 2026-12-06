defmodule Uform.ProfilesFixtures do
  @moduledoc """
  Test helpers for entities created via `Uform.Profiles` and `Uform.Paths`.
  """

  alias Uform.Paths
  alias Uform.Profiles

  @doc "Saves a profile for `scope`; `attrs` (string keys) override the defaults."
  def profile_fixture(scope, attrs \\ %{}) do
    defaults = %{
      "experience_years" => 6,
      "weekly_minutes" => 300,
      "session_minutes" => 20,
      "study_days" => [1, 2, 3, 4, 5],
      "pace" => "steady",
      "skills" => [
        %{"skill_key" => "reactjs", "level" => 4, "years" => 1},
        %{"skill_key" => "javascript", "level" => 4, "years" => 1},
        %{"skill_key" => "sql", "level" => 1, "years" => 1}
      ]
    }

    {:ok, profile} = Profiles.save_profile(scope, Map.merge(defaults, attrs))
    profile
  end

  @doc "Sets the active goal from a catalog template."
  def goal_fixture(scope, template \\ "elixir-backend-developer") do
    {:ok, goal} = Profiles.set_goal_from_template(scope, template)
    goal
  end

  @doc "A profile, a goal and a generated path planned from `today`; returns the path."
  def path_fixture(scope, today) do
    profile_fixture(scope)
    goal_fixture(scope)
    {:ok, path} = Paths.generate(scope, today)
    path
  end

  @doc """
  Stores minimal valid transfer notes on every step of the active path, so a
  Today or Path view in a test that isn't about the coach finds them cached and
  starts no model call (a call would outlive the test and its mock).
  """
  def coach_notes_fixture(scope) do
    notes = %{
      "carries_over" => [],
      "differs" => [],
      "pitfalls" => [],
      "adjust" => %{"action" => "keep", "pct" => 0, "reason" => "Fine as it is."},
      "micro_task" => "Try the basics for 20 minutes.",
      "doc_links" => []
    }

    for step <- Paths.active_path(scope).steps do
      {:ok, _} =
        Paths.put_step_coach(scope, step.id, %{"notes" => notes, "model" => "fixture"})
    end

    :ok
  end

  @doc """
  Stores a short explanation on every version of the path that has a diff, so
  a Progress view in a test that isn't about the coach finds it cached and
  starts no model call.
  """
  def replan_coach_fixture(scope) do
    for version <- Paths.list_versions(scope), is_map(version.diff) do
      {:ok, _} =
        Paths.put_path_coach(scope, version.id, %{
          "explanation" => ["This version changed the steps."],
          "model" => "fixture"
        })
    end

    :ok
  end
end
