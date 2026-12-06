defmodule UformWeb.Exports.MarkdownTest do
  use ExUnit.Case, async: true

  alias Uform.Paths.{LearningPath, PathStep, Progress}
  alias Uform.Planning.Schedule
  alias UformWeb.Exports.Markdown

  @today ~D[2026-12-06]
  @opts [goal_title: "Ship a Phoenix app", deadline: ~D[2026-12-31]]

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
        steps: steps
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
      |> Markdown.from_progress(@today, @opts)

    assert md =~ "# Ship a Phoenix app\n"
    assert md =~ "Version 2, Steady pace, 1.5 h left, finish Sun 20 Dec, deadline Thu 31 Dec."
    assert md =~ "## Steps\n"
    assert md =~ "- [x] Docker, done Sat 5 Dec\n"
    assert md =~ "- [ ] Elixir, from aware to proficient, 1.5 h, −13% from Docker\n"
    assert md =~ "- [x] ~~SQL~~ skipped\n"
    assert md =~ "- [ ] OTP, from aware to proficient, 30 min\n"
  end

  test "a transfer from a known skill, which isn't a step, takes its name from :names" do
    steps = [step(1, "Next.js", discount: 0.34, transfer_from: "reactjs")]
    names = %{"reactjs" => "React.js"}

    md = Markdown.from_progress(progress(steps), @today, @opts ++ [names: names])
    assert md =~ "- [ ] Next.js, from aware to proficient, 1.5 h, −34% from React.js\n"

    # without the name, the key stands in
    assert Markdown.from_progress(progress(steps), @today, @opts) =~ "−34% from reactjs\n"
  end

  test "steps come out in path order" do
    md = Markdown.from_progress(progress([step(2, "B", []), step(1, "A", [])]), @today, @opts)
    assert :binary.match(md, "A,") < :binary.match(md, "B,")
  end

  test "escapes markdown in names" do
    md = Markdown.from_progress(progress([step(1, "*Rust* [beta]", [])]), @today, @opts)
    assert md =~ "- [ ] \\*Rust\\* \\[beta\\], from"
  end
end
