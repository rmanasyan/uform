defmodule Uform.ProfilesFixtures do
  @moduledoc """
  Test helpers for entities created via `Uform.Profiles` and `Uform.Paths`.
  """

  alias Uform.Coach.{Fallback, StepSyllabus}
  alias Uform.Paths
  alias Uform.Planning.Syllabus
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
  Stores transfer notes on one step with something behind Today's
  "Reference" disclosure (a carry-over, a difference, a pitfall), so the
  notes zone beside its session card shows and can be asked again. The
  minimal notes of `coach_notes_fixture/1` add nothing to the card there, so
  that zone renders nothing.
  """
  def reference_notes_fixture(scope, step_id) do
    notes = %{
      "carries_over" => [
        %{"from" => "reactjs", "note" => "Components map to function components."}
      ],
      "differs" => ["State lives on the server."],
      "pitfalls" => ["Large lists in assigns."],
      "adjust" => %{"action" => "keep", "pct" => 0, "reason" => "Fine as it is."},
      "micro_task" => "Build a counter.",
      "doc_links" => []
    }

    {:ok, _} = Paths.put_step_coach(scope, step_id, %{"notes" => notes, "model" => "fixture"})
    :ok
  end

  @doc """
  Stores minimal valid transfer notes on every step of the active path, so a
  Today or Path view in a test that isn't about the coach finds them cached and
  starts no model call (a call would outlive the test and its mock). It
  stores the session cards too (`session_cards_fixture/1`).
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

    session_cards_fixture(scope)
  end

  @doc """
  Stores a topic list and every batch of session cards on every step of the
  active path, so Today in a test that isn't about session cards starts no
  `step_syllabus` or `topic_cards` call (a call outlives the test).

  The topics are the standard phases (`Uform.Coach.Fallback.syllabus/2`)
  stored as the coach's (`"model" => "fixture"`), fitted to the step's
  sessions at the profile's session length. Each batch is placed as the
  coach places it (`"first"`, `"topic"`), and each card names its place
  ("The idea for topic 2, session 1.") and has a quick check whose right
  answer is choice 1.
  """
  def session_cards_fixture(scope) do
    minutes = Profiles.get_profile(scope).session_minutes

    for step <- Paths.active_path(scope).steps do
      total = Syllabus.total_sessions(step.est_minutes, minutes)
      syllabus = Fallback.syllabus(step, total)

      cards =
        for {topic, t} <- syllabus.topics |> Syllabus.normalize(total) |> Enum.with_index(),
            b <- 0..(length(Syllabus.batches(topic.sessions)) - 1),
            into: %{} do
          {Syllabus.batch_key(t, b),
           %{
             "cards" => fixture_cards(t, topic.sessions, b),
             "first" => Syllabus.first_card(topic.sessions, b),
             "topic" => topic.title,
             "model" => "fixture"
           }}
        end

      {:ok, _} =
        Paths.put_step_coach(scope, step.id, %{
          "syllabus" => syllabus |> StepSyllabus.to_map() |> Map.put("model", "fixture"),
          "cards" => cards
        })
    end

    :ok
  end

  defp fixture_cards(topic, topic_sessions, batch) do
    first = Syllabus.first_card(topic_sessions, batch)

    for {kind, n} <- topic_sessions |> Syllabus.kinds(batch) |> Enum.with_index(first) do
      place = "topic #{topic + 1}, session #{n + 1}"

      %{
        "kind" => Atom.to_string(kind),
        "idea" => "The idea for #{place}.",
        "task" => "The task for #{place}.",
        "doc_url" => "",
        "check" => %{
          "question" => "The question for #{place}?",
          "choices" => ["Not this one", "The right one", "Not this either"],
          "answer" => 1,
          "why" => "It is the right one."
        }
      }
    end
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
