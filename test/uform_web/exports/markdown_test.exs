defmodule UformWeb.Exports.MarkdownTest do
  use ExUnit.Case, async: true

  alias Uform.Paths.{LearningPath, PathStep, Progress}
  alias Uform.Planning.Schedule
  alias UformWeb.Exports.Markdown

  @today ~D[2026-12-06]

  defp step(position, name, attrs) do
    struct!(
      PathStep,
      Keyword.merge(
        [
          position: position,
          skill_key: String.downcase(name),
          name: name,
          from_level: 1,
          to_level: 3,
          est_minutes: 90,
          discount: 0.0,
          status: :pending
        ],
        attrs
      )
    )
  end

  defp progress(steps) do
    schedule = %Schedule{
      sessions: [%{date: ~D[2026-12-08], step_key: "x", minutes: 20}],
      finish_on: ~D[2026-12-20],
      total_minutes: 20,
      daily_minutes: 20,
      pace: :steady
    }

    %Progress{
      path: %LearningPath{
        version: 2,
        profile_id: "p1",
        goal: %{title: "Ship a Phoenix app"},
        steps: steps,
        budget_snapshot: %{
          "weekly_minutes" => 180,
          "session_minutes" => 20,
          "study_days" => [1, 3],
          "pace" => "steady",
          "deadline" => "2026-12-31"
        }
      },
      next_step: nil,
      done_count: 1,
      step_count: length(steps),
      remaining_minutes: 90,
      paces: %{
        sprint: {:error, :no_study_time},
        steady: {:ok, schedule},
        gentle: {:error, :no_study_time}
      },
      selected: :steady,
      missed_this_week: 0,
      logged_today: 0,
      step_remaining: %{}
    }
  end

  test "heading, summary and one line per step state" do
    md =
      progress([
        step(1, "Docker", status: :done, done_at: ~U[2026-12-05 10:00:00Z]),
        step(2, "Elixir", est_minutes: 90, discount: 0.13, transfer_from: "docker"),
        step(3, "SQL", status: :skipped),
        step(4, "OTP", est_minutes: 30)
      ])
      |> Markdown.from_progress(@today)

    assert md =~ "# Ship a Phoenix app\n"
    assert md =~ "Version 2, Steady pace, 1.5 h left, finish Sun 20 Dec, deadline Thu 31 Dec."
    assert md =~ "## Steps\n"
    assert md =~ "- [x] Docker, done Sat 5 Dec\n"
    assert md =~ "- [ ] Elixir, from aware to proficient, 1.5 h, −13% from Docker\n"
    assert md =~ "- [x] ~~SQL~~ skipped\n"
    assert md =~ "- [ ] OTP, from aware to proficient, 30 min\n"
  end

  test "steps come out in path order" do
    md = Markdown.from_progress(progress([step(2, "B", []), step(1, "A", [])]), @today)
    assert :binary.match(md, "A,") < :binary.match(md, "B,")
  end

  test "escapes markdown in names" do
    md = Markdown.from_progress(progress([step(1, "*Rust* [beta]", [])]), @today)
    assert md =~ "- [ ] \\*Rust\\* \\[beta\\], from"
  end
end
