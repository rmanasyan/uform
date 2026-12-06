defmodule UformWeb.ReviewComponentsTest do
  @moduledoc """
  Shared components after the UI review (M3.5, D9): the budget meter labels
  the deadline under its tick and the right end with the finish date when
  over, the transfer hatch means transfer only, and origin tags are in
  sentence case.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp html(component, assigns),
    do: render_component(component, assigns) |> LazyHTML.from_fragment()

  @today ~D[2026-12-05]

  describe "budget_meter/1" do
    test "over: the deadline sits under its tick, the right end is the finish" do
      doc =
        html(&UformComponents.budget_meter/1,
          id: "b",
          today: @today,
          finish_on: ~D[2027-04-01],
          deadline: ~D[2027-02-15],
          remaining_minutes: 5952
        )

      [style] = doc |> LazyHTML.query("#b-deadline") |> LazyHTML.attribute("style")
      assert style =~ ~r/left: 61\.\d+%; transform: translateX\(-61\.\d+%\)/
      assert doc |> LazyHTML.query("#b-finish") |> LazyHTML.text() =~ "Thu 1 Apr 2027"
    end

    test "fits: the deadline is the right end, and no finish label" do
      doc =
        html(&UformComponents.budget_meter/1,
          id: "b",
          today: @today,
          finish_on: ~D[2027-04-01],
          deadline: ~D[2027-06-30],
          remaining_minutes: 5952
        )

      assert doc |> LazyHTML.query("#b-deadline") |> Enum.count() == 1
      assert doc |> LazyHTML.query("#b-deadline[style]") |> Enum.empty?()
      assert doc |> LazyHTML.query("#b-finish") |> Enum.empty?()
    end
  end

  describe "estimate_bar/1" do
    test "experience alone draws no hatch" do
      doc =
        html(&UformComponents.estimate_bar/1,
          minutes: 90,
          base_minutes: 100,
          experience_factor: 0.9
        )

      assert LazyHTML.query(doc, ".hatch-saved") |> Enum.empty?()
    end

    test "the hatch is the transfer's share of the baseline" do
      doc =
        html(&UformComponents.estimate_bar/1,
          minutes: 384,
          base_minutes: 656,
          discount: 0.35,
          experience_factor: 0.9,
          transfer_from: "React.js"
        )

      [style] = doc |> LazyHTML.query(".hatch-saved") |> LazyHTML.attribute("style")
      assert style == "width: 35.06%"
    end
  end

  test "origin tags are in sentence case, and skills uform added carry none" do
    text = fn origin ->
      html(&UformComponents.origin_tag/1, origin: origin) |> LazyHTML.text() |> String.trim()
    end

    assert text.(:user) == "Custom"
    assert text.(:ai) == "AI"
    assert text.(:added) == ""
    assert text.(:kit) == ""
  end
end
