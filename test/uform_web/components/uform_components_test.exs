defmodule UformWeb.UformComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp html(component, assigns),
    do: render_component(component, assigns) |> LazyHTML.from_fragment()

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
    assert text =~ "Planned with your updated week."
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
end
