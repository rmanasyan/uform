defmodule UformWeb.UformComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp html(component, assigns),
    do: render_component(component, assigns) |> LazyHTML.from_fragment()

  describe "ai_badge/1 asking again" do
    test "looks the same, so nothing beside it moves, and says it is asking" do
      at_rest = html(&UformComponents.ai_badge/1, status: :cached, reason: "AI is overloaded")

      asking =
        html(&UformComponents.ai_badge/1,
          status: :cached,
          reason: "AI is overloaded",
          asking: true
        )

      [badge] = asking |> LazyHTML.query("[role=status]") |> Enum.to_list()
      assert LazyHTML.attribute(badge, "data-status") == ["cached"]
      assert LazyHTML.attribute(badge, "aria-atomic") == ["true"]
      # the same words and tint on screen, read as "Asking again" until it settles
      assert LazyHTML.attribute(badge, "class") ==
               at_rest |> LazyHTML.query("[role=status]") |> LazyHTML.attribute("class")

      assert badge |> LazyHTML.query(".sr-only") |> LazyHTML.text() == "Asking again"

      assert badge |> LazyHTML.query("[aria-hidden=true]") |> LazyHTML.text() =~
               "Saved answer (AI is overloaded)"
    end

    test "at rest hides none of its words and has no asking line" do
      doc = html(&UformComponents.ai_badge/1, status: :fallback, label: "Self-check")

      assert doc |> LazyHTML.query(".sr-only") |> Enum.count() == 0
      assert doc |> LazyHTML.query("[aria-hidden=true]") |> LazyHTML.text() == ""
    end
  end

  describe "ask_again/1" do
    defp button(assigns) do
      doc = html(&UformComponents.ask_again/1, assigns)
      [button] = doc |> LazyHTML.query("button") |> Enum.to_list()
      classes = button |> LazyHTML.attribute("class") |> List.first() |> String.split()
      {button, classes}
    end

    test "sends its event with its value, labelled, in the AI tint" do
      {button, class} =
        button(id: "r", event: "retry", "phx-value-id": "s1", "aria-label": "Ask again: SQL")

      assert LazyHTML.attribute(button, "phx-click") == ["retry"]
      assert LazyHTML.attribute(button, "phx-value-id") == ["s1"]
      assert LazyHTML.attribute(button, "aria-label") == ["Ask again: SQL"]
      assert LazyHTML.attribute(button, "aria-busy") == ["false"]
      assert LazyHTML.text(button) =~ "Ask again"
      assert "text-ai-soft-ink!" in class
      refute "cursor-progress" in class
    end

    test "while busy it keeps its colour, turns its arrow and says so" do
      {button, class} = button(id: "r", event: "retry", busy?: true)

      assert LazyHTML.attribute(button, "aria-busy") == ["true"]
      assert LazyHTML.attribute(button, "data-busy-server") != []
      # the button's own click spinner stays hidden: the server says when it's done
      assert button |> LazyHTML.query(".hero-arrow-path-mini:not(.hidden)") |> Enum.count() == 1
      assert "cursor-progress" in class
      assert "text-ai-soft-ink!" in class
    end

    test "the plain tone is the quiet ghost" do
      {_button, class} = button(id: "r", event: "retry", tone: :plain)
      refute "text-ai-soft-ink!" in class
      assert "text-ink-muted" in class
    end
  end

  describe "estimate_bar/1" do
    test "shows the estimate, the struck baseline and the transfer saving" do
      doc =
        html(&UformComponents.estimate_bar/1,
          minutes: 384,
          base_minutes: 656,
          discount: 0.35,
          transfer_from: "React.js"
        )

      text = LazyHTML.text(doc)
      assert text =~ "6.4 h"
      assert text =~ "10.9 h"
      assert text =~ "−35% from React.js"
      assert LazyHTML.query(doc, ".hatch-saved") |> Enum.count() == 1
    end

    test "says what is left once study has started" do
      doc = html(&UformComponents.estimate_bar/1, minutes: 708, base_minutes: 800, progress: 24)

      # what a screen reader reads: each reading's plain copy, around "left of"
      assert doc |> LazyHTML.text() =~ " h left of 11.8 h"

      assert doc
             |> LazyHTML.query("[data-reading] .sr-only")
             |> Enum.map(&LazyHTML.text/1)
             |> Enum.take(2) == ["11.4 h", "11.8 h"]

      refute html(&UformComponents.estimate_bar/1, minutes: 708, base_minutes: 800)
             |> LazyHTML.text() =~ "left of"
    end

    test "explains the experience factor in sentence case" do
      text = fn factor ->
        html(&UformComponents.estimate_bar/1,
          minutes: 100,
          base_minutes: 100,
          experience_factor: factor
        )
        |> LazyHTML.text()
      end

      assert text.(0.9) =~ "−10% for experience"
      assert text.(0.85) =~ "−15% for experience"
      assert text.(1.2) =~ "+20% while you're new to the field"
      refute text.(1.0) =~ "experience"
      refute text.(1.0) =~ "new to the field"
    end

    test "draws no saving when the estimate is not below the baseline" do
      doc = html(&UformComponents.estimate_bar/1, minutes: 120, base_minutes: 100)

      assert LazyHTML.query(doc, ".hatch-saved") |> Enum.empty?()
      refute LazyHTML.text(doc) =~ "−"
    end
  end

  describe "budget_meter/1" do
    @today ~D[2026-12-05]

    test "says how far past the deadline the finish falls" do
      doc =
        html(&UformComponents.budget_meter/1,
          today: @today,
          finish_on: ~D[2027-07-08],
          deadline: ~D[2027-06-30],
          remaining_minutes: 9222
        )

      assert LazyHTML.text(doc) =~ "over by 8 days"
    end

    test "says how many days are to spare when it fits" do
      doc =
        html(&UformComponents.budget_meter/1,
          today: @today,
          finish_on: ~D[2027-06-20],
          deadline: ~D[2027-06-30],
          remaining_minutes: 600
        )

      assert LazyHTML.text(doc) =~ "fits, 10 days to spare"
    end

    test "shows the finish date alone without a deadline" do
      doc =
        html(&UformComponents.budget_meter/1,
          today: @today,
          finish_on: ~D[2027-06-20],
          remaining_minutes: 600
        )

      assert LazyHTML.text(doc) =~ "no deadline"
      assert LazyHTML.text(doc) =~ "Sun 20 Jun 2027"
    end
  end

  test "level_picker/1 checks the current level and hides levels below min" do
    doc = html(&UformComponents.level_picker/1, id: "lp", name: "level", value: "3", min: 1)

    values = doc |> LazyHTML.query("input[type=radio]") |> LazyHTML.attribute("value")
    assert values == ~w(1 2 3 4)
    assert doc |> LazyHTML.query("input[checked]") |> LazyHTML.attribute("value") == ["3"]
  end

  test "diff_list/1 groups changes and shows both deltas" do
    diff = %{
      "added" => [%{"key" => "graphql", "to" => 2}],
      "removed" => [],
      "moved" => [%{"key" => "ecto", "to" => 3}],
      "delta_minutes" => 90,
      "delta_finish_days" => -2
    }

    text =
      html(&UformComponents.diff_list/1, diff: diff, names: %{"graphql" => "GraphQL"})
      |> LazyHTML.text()

    assert text =~ "Added"
    assert text =~ "GraphQL"
    assert text =~ "Moved"
    assert text =~ "ecto"
    refute text =~ "Removed"
    assert text =~ "+1.5 h"
    assert text =~ "2 days sooner"
  end

  test "diff_list/1 notes a changed week, and renders diffs stored without the flag" do
    diff = %{
      "added" => [],
      "removed" => [],
      "moved" => [],
      "delta_minutes" => 0,
      "delta_finish_days" => 0
    }

    old_text = html(&UformComponents.diff_list/1, diff: diff) |> LazyHTML.text()
    assert old_text =~ "Same steps in the same order."
    refute old_text =~ "updated week"

    text =
      html(&UformComponents.diff_list/1, diff: Map.put(diff, "budget_changed", true))
      |> LazyHTML.text()

    assert text =~ "no change"
    assert text =~ "same finish date"
    assert text =~ "Planned with your updated week or deadline."
  end

  test "diff_list/1 tags a removed step that was done with the version that kept it" do
    diff = %{
      "added" => [],
      "removed" => [
        %{"key" => "sql", "to" => 2, "was" => "done"},
        %{"key" => "docker", "to" => 2}
      ],
      "moved" => [],
      "delta_minutes" => -60,
      "delta_finish_days" => -1
    }

    names = %{"sql" => "SQL", "docker" => "Docker"}
    doc = html(&UformComponents.diff_list/1, diff: diff, names: names, previous_version: 2)

    [done] = doc |> LazyHTML.query("li[data-was=done]") |> Enum.to_list()
    assert LazyHTML.text(done) =~ "SQL"
    assert done |> LazyHTML.query(".rounded-chip") |> LazyHTML.text() =~ "done, kept in version 2"

    [pending] = doc |> LazyHTML.query("li:not([data-was])") |> Enum.to_list()
    assert LazyHTML.text(pending) =~ "Docker"
    refute LazyHTML.text(pending) =~ "kept in version"
  end

  test "diff_list/1 renders a removed step stored without the mark as before" do
    diff = %{
      "added" => [],
      "removed" => [%{"key" => "docker", "to" => 2}],
      "moved" => [],
      "delta_minutes" => -60,
      "delta_finish_days" => -1
    }

    doc = html(&UformComponents.diff_list/1, diff: diff, previous_version: 1)

    assert doc |> LazyHTML.query("li[data-was]") |> Enum.count() == 0
    refute LazyHTML.text(doc) =~ "kept in version"
    assert LazyHTML.text(doc) =~ "docker"
  end

  test "segmented/1 sends the choice as phx-value-option, one id per option" do
    assigns = %{}

    doc =
      rendered_to_string(~H"""
      <UformComponents.segmented id="pace" label="Pace" event="set_pace" selected={:steady}>
        <:option :for={pace <- [:sprint, :steady]} value={pace} detail="Mon 1 Mar">
          {pace}
        </:option>
      </UformComponents.segmented>
      """)
      |> LazyHTML.from_fragment()

    buttons = LazyHTML.query(doc, "button")
    assert LazyHTML.attribute(buttons, "id") == ["pace-sprint", "pace-steady"]
    assert LazyHTML.attribute(buttons, "phx-value-option") == ["sprint", "steady"]
    assert LazyHTML.attribute(buttons, "phx-value-value") == []
    assert doc |> LazyHTML.query("#pace-steady[aria-pressed=true]") |> Enum.count() == 1
    assert doc |> LazyHTML.query(".opacity-80") |> Enum.empty?()
  end

  test "segmented/1 at size sm is one compact row: 32 px, 44 px on phones" do
    assigns = %{}

    doc =
      rendered_to_string(~H"""
      <UformComponents.segmented id="view" label="Show as" event="v" selected="list" size={:sm}>
        <:option value="list">List</:option>
        <:option value="graph">Graph</:option>
      </UformComponents.segmented>
      """)
      |> LazyHTML.from_fragment()

    assert doc |> LazyHTML.query("#view.grid-flow-col") |> Enum.count() == 1
    assert doc |> LazyHTML.query("button.h-8.max-sm\\:h-11") |> Enum.count() == 2
    assert doc |> LazyHTML.query("button.min-h-12") |> Enum.empty?()
    assert doc |> LazyHTML.query("#view-list[aria-pressed=true]") |> Enum.count() == 1
  end

  test "setup_needed/1 keeps each screen's ids and its own sentence" do
    assigns = %{}

    doc =
      rendered_to_string(~H"""
      <UformComponents.setup_needed status={:no_goal}>
        Pick a goal for this.
      </UformComponents.setup_needed>
      <UformComponents.setup_needed status={:no_profile} />
      <UformComponents.setup_needed status={:no_path} />
      """)
      |> LazyHTML.from_fragment()

    assert doc
           |> LazyHTML.query("#no-goal a#pick-goal[href='/profile?step=goal']")
           |> Enum.count() == 1

    assert doc |> LazyHTML.query("#no-goal") |> LazyHTML.text() =~ "Pick a goal for this."

    assert doc |> LazyHTML.query("#no-profile a#set-up-profile[href='/profile']") |> Enum.count() ==
             1

    assert doc
           |> LazyHTML.query("#no-path a#plan-goal[href='/profile?step=goal']")
           |> Enum.count() ==
             1
  end

  test "step_card/1 passes the experience factor to its estimate bar" do
    assigns = %{}

    text =
      rendered_to_string(~H"""
      <UformComponents.step_card
        id="s"
        name="Elixir"
        from={0}
        to={3}
        minutes={1782}
        base_minutes={1980}
        experience_factor={0.9}
      />
      """)
      |> LazyHTML.from_fragment()
      |> LazyHTML.text()

    assert text =~ "−10% for experience"
  end

  test "step_card/1 marks today's step for assistive tech" do
    assigns = %{}

    doc =
      rendered_to_string(~H"""
      <UformComponents.step_card
        id="s"
        position={3}
        name="Elixir"
        from={0}
        to={3}
        minutes={1782}
        base_minutes={1980}
        state={:current}
      />
      """)
      |> LazyHTML.from_fragment()

    assert doc |> LazyHTML.query("[aria-current=step]") |> Enum.count() == 1
    assert LazyHTML.text(doc) =~ "proficient"
  end

  describe "coach_text/1" do
    defp coach_html(text), do: html(&UformComponents.coach_text/1, %{text: text})

    test "sets backtick spans in code and keeps the rest as text" do
      doc = coach_html("Run `mix new calc` first, then `mix test`.")

      assert doc |> LazyHTML.query("code") |> LazyHTML.text() == "mix new calcmix test"
      assert doc |> LazyHTML.query("code") |> Enum.count() == 2
      assert doc |> LazyHTML.text() |> String.trim() == "Run mix new calc first, then mix test."
    end

    test "a number stays with its unit (no break between them)" do
      doc = coach_html("That cuts 7.2 h and `run 3 h` stays, finish 11 days sooner.")

      text = LazyHTML.text(doc)
      assert text =~ "7.2\u00A0h"
      assert text =~ "11\u00A0days sooner"
      # code is left as written
      assert text =~ "run 3 h"
    end

    test "a number stays with its unit in text with an unmatched backtick" do
      doc = coach_html("Spend 20 minutes with `mix, then 2 h more")

      assert LazyHTML.text(doc) =~ "20\u00A0minutes with `mix, then 2\u00A0h more"
    end

    test "an unmatched backtick stays as written, with no code" do
      doc = coach_html("Run `mix new calc and stop")

      assert doc |> LazyHTML.query("code") |> Enum.count() == 0
      assert LazyHTML.text(doc) =~ "Run `mix new calc and stop"
    end

    test "HTML in text or inside a span is escaped, never markup" do
      doc = coach_html("Try <b>x</b> and `<b>y</b>`")

      assert doc |> LazyHTML.query("b") |> Enum.count() == 0
      assert doc |> LazyHTML.query("code") |> LazyHTML.text() == "<b>y</b>"
      assert LazyHTML.text(doc) =~ "<b>x</b>"
    end

    test "plain text has no code" do
      doc = coach_html("Nothing special.")
      assert doc |> LazyHTML.query("code") |> Enum.count() == 0
      assert LazyHTML.text(doc) =~ "Nothing special."
    end
  end
end
