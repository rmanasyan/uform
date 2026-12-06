defmodule UformWeb.UformComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias Uform.Coach.{Result, TopicCards, TransferNotes}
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

    test "a label can say what it refreshes" do
      {button, _class} = button(id: "r", event: "retry", label: "Ask for new notes")
      assert LazyHTML.text(button) =~ "Ask for new notes"
      refute LazyHTML.text(button) =~ "Ask again"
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

  describe "session_card/1" do
    test "shows topic, session, idea and task" do
      doc = card_html()

      # the title leads, its sentence right after it, the badge in the same
      # row (at its end from sm, after the sentence on phones)
      assert text(doc, "#c-topic") == "Pattern matching"
      assert count(doc, "#c-topic + #c-session + #c-badge") == 1
      # one sentence under it, its figures readings, no "A · B" string
      assert readings(doc, "#c-session") == ["2 of 7", "3 of 12"]
      assert text(doc, "#c-session") =~ ", for practice."
      refute text(doc, "#c-session") =~ "·"
      # the idea is the card's lede, with no label of its own
      assert text(doc, "#c-idea") =~ "A case tries each pattern in order"
      refute text(doc, "#c") =~ "The idea"
      assert text(doc, "#c-task") =~ "Your task"
      assert text(doc, "#c-task") =~ "Write a function that takes {:ok, value}"
      assert text(doc, "#c-question") =~ "What happens when no clause of a case matches?"

      [link] = doc |> LazyHTML.query("#c-doc") |> Enum.to_list()

      assert LazyHTML.attribute(link, "href") == [
               "https://hexdocs.pm/elixir/pattern-matching.html"
             ]

      assert LazyHTML.attribute(link, "rel") == ["noopener noreferrer"]

      choices = doc |> LazyHTML.query("#c-check button") |> Enum.to_list()
      assert length(choices) == 4

      for {choice, n} <- Enum.with_index(choices) do
        assert LazyHTML.attribute(choice, "id") == ["c-choice-#{n}"]
        assert LazyHTML.attribute(choice, "type") == ["button"]
        assert LazyHTML.attribute(choice, "phx-click") == ["pick_choice"]
        assert LazyHTML.attribute(choice, "phx-value-step") == ["step-1"]
        assert LazyHTML.attribute(choice, "phx-value-topic") == ["2"]
        assert LazyHTML.attribute(choice, "phx-value-card") == ["1"]
        assert LazyHTML.attribute(choice, "phx-value-index") == ["#{n}"]
      end

      # the result region is there before a pick, empty, so the pick is announced
      assert LazyHTML.attribute(LazyHTML.query(doc, "#c-result"), "role") == ["status"]
      assert text(doc, "#c-result") == ""
      assert count(doc, "#c [data-state]") == 0
    end

    test "a picked right answer marks it and says Right." do
      doc = card_html(picked: 1)

      assert count(doc, "#c-choice-1[data-state=right]") == 1
      assert count(doc, "[data-state=wrong], [data-state=missed]") == 0
      assert text(doc, "#c-choice-1") =~ "your pick, right"

      result = text(doc, "#c-result[role=status]")
      assert result =~ "Right."
      assert result =~ "A case must match"
      refute result =~ "Not quite."
    end

    test "a picked wrong answer marks both and says Not quite." do
      doc = card_html(picked: 0)

      assert count(doc, "#c-choice-0[data-state=wrong]") == 1
      assert count(doc, "#c-choice-1[data-state=missed]") == 1
      assert count(doc, "[data-state=right]") == 0
      assert text(doc, "#c-choice-0") =~ "your pick, not right"
      assert text(doc, "#c-choice-1") =~ "the right answer"
      # the right answer is the filled tile; the miss keeps the surface
      assert class(doc, "#c-choice-1") =~ "bg-ok-soft"
      assert class(doc, "#c-choice-0") =~ "bg-surface"
      refute class(doc, "#c-choice-0") =~ "danger-soft"
      # the rest step back
      assert class(doc, "#c-choice-2") =~ "border-transparent"

      result = text(doc, "#c-result[role=status]")
      assert result =~ "Not quite."
      assert result =~ "A case must match"
    end

    test "buttons are disabled once picked" do
      assert count(card_html(), "#c-check button[disabled]") == 0
      assert count(card_html(picked: 2), "#c-check button[disabled]") == 4
    end

    test "a fallback card shows the write-it-down line and the Standard session badge" do
      doc =
        card_html(
          card: fallback_card(),
          result: %Result{status: :fallback, reason: :overloaded}
        )

      assert text(doc, "#c-reflect") =~ "Before you log it, write down one thing you learned."
      assert count(doc, "#c-check") == 0
      assert count(doc, "button[phx-click=pick_choice]") == 0
      assert count(doc, "#c-doc") == 0

      [badge] = doc |> LazyHTML.query("#c-badge") |> Enum.to_list()
      assert LazyHTML.attribute(badge, "data-status") == ["fallback"]
      assert LazyHTML.text(badge) =~ "Standard session"
      assert LazyHTML.text(badge) =~ "AI is overloaded"
    end

    test "loading shows the skeleton" do
      doc = card_html(state: :loading, card: nil, slot: nil, result: nil)

      assert count(doc, "#c-skeleton[aria-hidden=true]") == 1
      assert LazyHTML.attribute(LazyHTML.query(doc, "section#c"), "aria-busy") == ["true"]
      assert text(doc, "#c-badge[role=status]") =~ "Writing this session"
      assert count(doc, "#c-idea, #c-task, #c-check, #c-topic") == 0
    end

    test "while the cards load, a known topic keeps its lines" do
      doc = card_html(state: :loading, card: nil, result: nil)

      assert count(doc, "#c-skeleton") == 1
      assert text(doc, "#c-topic") == "Pattern matching"
      assert readings(doc, "#c-session") == ["2 of 7", "3 of 12"]
    end

    test "a doc link shows only when it passes the allow-list" do
      card = %{sample_card() | doc_url: "https://example.com/elixir"}
      assert count(card_html(card: card), "#c-doc") == 0
    end

    test "the topic's tally waits for a pick, then says what it counts in the result line" do
      # before a pick nothing sits beside "Quick check"
      doc = card_html(tally: %{right: 1, answered: 2})
      assert count(doc, "#c-tally") == 0
      assert count(doc, "#c-check > h4 + #c-question") == 1

      doc = card_html(picked: 1, tally: %{right: 2, answered: 3})
      assert count(doc, "#c-result #c-tally") == 1
      assert readings(doc, "#c-tally") == ["2 of 3"]
      assert text(doc, "#c-tally") =~ "That's"
      assert text(doc, "#c-tally") =~ "right in this topic."
    end

    test "the result line can take focus, since a pick disables the button pressed" do
      for picked <- [nil, 1] do
        doc = card_html(picked: picked)
        assert LazyHTML.attribute(LazyHTML.query(doc, "#c-result"), "tabindex") == ["-1"]
        # the global ring shows there, drawn inside its edge
        refute class(doc, "#c-result") =~ "outline-none"
        assert class(doc, "#c-result") =~ "-outline-offset-2"
      end
    end

    test "the choices stack in one column held to the measure" do
      group = class(card_html(), "#c-check [role=group]")

      assert group =~ "max-w-[60ch]"
      refute group =~ "grid-cols-2"
    end

    test "its actions sit at its foot, after the check or the write-it-down line" do
      for {card, before} <- [{sample_card(), "#c-check"}, {fallback_card(), "#c-reflect"}] do
        doc = card_with_actions(card: card)

        assert count(doc, "#c > #c-actions:last-child #log") == 1
        assert count(doc, "#{before} + #c-actions") == 1
      end

      # while the card loads, they stay where they will be
      doc = card_with_actions(state: :loading, card: nil)
      assert count(doc, "#c-skeleton + #c-actions #log") == 1

      assert count(card_html(), "#c-actions") == 0
    end
  end

  describe "coach_notes/1 as reference" do
    @full_notes %{
      "carries_over" => [
        %{"from" => "reactjs", "note" => "Components map to function components."},
        %{"from" => "experience", "note" => "You think in events."}
      ],
      "differs" => ["State lives on the server."],
      "pitfalls" => ["Large lists in assigns."],
      "adjust" => %{"action" => "shorten", "pct" => 20, "reason" => "You know components."},
      "micro_task" => "Build a counter.",
      "doc_links" => [%{"title" => "Ecto docs", "url" => "https://hexdocs.pm/ecto"}]
    }

    @plain_notes %{
      @full_notes
      | "carries_over" => [],
        "differs" => [],
        "pitfalls" => [],
        "doc_links" => [],
        "adjust" => %{"action" => "keep", "pct" => 0, "reason" => "Fine."}
    }

    defp notes_html(reference, stored \\ @full_notes, extra \\ %{}) do
      notes = TransferNotes.load(stored)

      html(
        &UformComponents.coach_notes/1,
        Map.merge(
          %{
            id: "n",
            result: %Result{status: :ai, value: notes},
            step_id: "step-1",
            step_name: "LiveView",
            minutes: 600,
            names: %{"reactjs" => "React.js"},
            reference: reference
          },
          extra
        )
      )
    end

    defp result(status, reason, stored \\ @full_notes),
      do: %Result{status: status, reason: reason, value: TransferNotes.load(stored)}

    test "keeps the suggestion in view and the rest behind Reference, with no Try this" do
      doc = notes_html(true)

      assert text(doc, "#n-adjust") =~ "This step could take about"
      assert count(doc, "#n-task") == 0
      refute text(doc, "#n") =~ "Try this"

      # the badge, the disclosure and the refresh share one row, the zone's head
      assert count(doc, "#n > div:first-child > #n-badge + #n-more-toggle + #n-refresh") == 1
      assert text(doc, "#n-refresh") == "Ask for new notes"

      assert LazyHTML.attribute(LazyHTML.query(doc, "#n-refresh"), "aria-label") == [
               "Ask for new notes on LiveView"
             ]

      assert text(doc, "#n-more-toggle[aria-expanded=false]") == "Reference"
      assert text(doc, "#n-more #n-carries") =~ "from React.js: Components map"
      assert text(doc, "#n-more #n-carries") =~ "from your experience: You think in events."
      assert text(doc, "#n-more #n-differs") =~ "State lives on the server."
      assert text(doc, "#n-more #n-pitfalls") =~ "Large lists in assigns."
      assert count(doc, ~s|#n-more a[href="https://hexdocs.pm/ecto"]|) == 1
      assert count(doc, "#n-carries-more") == 0
    end

    test "without it the task and the first carry-over stay in view" do
      doc = notes_html(false)

      assert text(doc, "#n-task") =~ "Try this"
      assert text(doc, "#n-carries") =~ "Components map"
      refute text(doc, "#n-more") =~ "Components map"
      assert text(doc, "#n-more #n-carries-more") =~ "You think in events."
      assert text(doc, "#n-more-toggle") == "More from the coach"
      assert text(doc, "#n-refresh") == "Ask again"
    end

    test "with nothing more than the micro-task, it renders nothing at all" do
      assert count(notes_html(true, @plain_notes), "#n") == 0

      # nor while asking again over it
      asking = %{result: {:loading, result(:ai, nil, @plain_notes)}}
      assert count(notes_html(true, @plain_notes, asking), "#n") == 0

      # the first answer is still on its way: the zone shows it is coming
      doc = notes_html(true, @plain_notes, %{result: :loading})
      assert count(doc, "#n-badge[data-status=loading]") == 1

      # off Today the badge row stays
      assert count(notes_html(false, @plain_notes), "#n-badge") == 1
    end

    test "with the suggestion alone, the head row has no disclosure" do
      doc = notes_html(true, %{@plain_notes | "adjust" => @full_notes["adjust"]})

      assert count(doc, "#n > div:first-child > #n-badge + #n-refresh") == 1
      assert count(doc, "#n-more-toggle, #n-more") == 0
      assert text(doc, "#n-adjust") =~ "This step could take about"
    end

    test "leaves out a badge that would repeat the panel's AI-off chip, keeps an AI one" do
      for {status, reason} <- [{:fallback, :overloaded}, {:cached, :timeout}] do
        doc = notes_html(true, @full_notes, %{result: result(status, reason), ai_off_shown: true})

        assert count(doc, "#n-badge") == 0
        assert count(doc, "#n > div:first-child > #n-more-toggle + #n-refresh") == 1
      end

      for {status, reason} <- [{:ai, nil}, {:cached, nil}] do
        doc = notes_html(true, @full_notes, %{result: result(status, reason), ai_off_shown: true})
        assert count(doc, "#n-badge[data-status=#{status}]") == 1
      end

      # without the flag a fallback keeps its own
      doc = notes_html(true, @full_notes, %{result: result(:fallback, :overloaded)})
      assert count(doc, "#n-badge[data-status=fallback]") == 1
    end

    test "can open with Reference shown" do
      doc = notes_html(true, @full_notes, %{open: true})

      assert count(doc, "#n-more-toggle[aria-expanded=true]") == 1
      refute class(doc, "#n-more") =~ "hidden"
      assert class(notes_html(true), "#n-more") =~ "hidden"
    end
  end

  describe "session_card/1 kinds and badges" do
    test "each kind is said in words, never practise as a noun" do
      for {kind, words} <- [
            try: "to try it out",
            practise: "for practice",
            use: "to put it to use"
          ] do
        doc = card_html(slot: %{sample_slot() | kind: kind})
        assert text(doc, "#c-session") =~ ", #{words}."
        refute text(doc, "#c-session") =~ "practise"
      end
    end

    test "a stored card's badge never calls it an answer" do
      doc = card_html(result: %Result{status: :cached})

      assert text(doc, "#c-badge") =~ "Saved card"
      refute text(doc, "#c-badge") =~ "answer"
    end
  end

  defp card_html(overrides \\ []) do
    assigns =
      Map.merge(
        %{
          id: "c",
          step_id: "step-1",
          result: %Result{status: :ai},
          slot: sample_slot(),
          topic_title: "Pattern matching",
          topic_count: 12,
          card: sample_card()
        },
        Map.new(overrides)
      )

    html(&UformComponents.session_card/1, assigns)
  end

  # The card with Today's actions in its slot.
  defp card_with_actions(overrides) do
    assigns =
      Map.merge(
        %{result: %Result{status: :ai}, card: sample_card(), state: :ready},
        Map.new(overrides)
      )

    ~H"""
    <UformComponents.session_card
      id="c"
      step_id="step-1"
      state={@state}
      result={@result}
      slot={sample_slot()}
      topic_title="Pattern matching"
      topic_count={12}
      card={@card}
    >
      <:actions><button id="log" type="button">Log 20 min</button></:actions>
    </UformComponents.session_card>
    """
    |> rendered_to_string()
    |> LazyHTML.from_fragment()
  end

  defp text(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.text() |> squish()

  defp class(doc, selector),
    do: doc |> LazyHTML.query(selector) |> LazyHTML.attribute("class") |> Enum.join(" ")

  # What each reading inside `selector` reads aloud (its one plain copy).
  defp readings(doc, selector) do
    doc
    |> LazyHTML.query("#{selector} [data-reading] > .sr-only")
    |> Enum.map(&LazyHTML.text/1)
  end

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()
  defp squish(text), do: text |> String.replace(~r/\s+/u, " ") |> String.trim()

  defp sample_slot,
    do: %{topic: 2, card: 1, batch: 0, in_batch: 1, kind: :practise, topic_sessions: 7, total: 84}

  defp sample_card do
    %TopicCards.Card{
      kind: :practise,
      idea: "A `case` tries each pattern in order and runs the first one that matches.",
      task:
        "Write a function that takes `{:ok, value}` or `{:error, reason}` and returns a sentence.",
      doc_url: "https://hexdocs.pm/elixir/pattern-matching.html",
      check: %TopicCards.Card.Check{
        question: "What happens when no clause of a `case` matches?",
        choices: [
          "It returns `nil`",
          "It raises a `CaseClauseError`",
          "It runs the last clause",
          "It returns the input"
        ],
        answer: 1,
        why: "A `case` must match: with no matching clause it raises."
      }
    }
  end

  defp fallback_card do
    %TopicCards.Card{
      kind: :practise,
      idea: "Match tuples and maps in function heads.",
      task:
        "With the docs closed, write what you did last session on pattern matching again " <>
          "from memory. Where you get stuck, look it up, close the docs and carry on, then " <>
          "make it do one thing more.",
      doc_url: "",
      check: nil
    }
  end
end
