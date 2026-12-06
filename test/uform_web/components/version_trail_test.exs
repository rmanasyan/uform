defmodule UformWeb.VersionTrailTest do
  @moduledoc """
  The version trail after review (M3.5, D9): an earlier version is a
  filled point, never a hollow box, and a diff says plainly what changed.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp diff(attrs) do
    Map.merge(
      %{
        "added" => [],
        "removed" => [],
        "moved" => [],
        "delta_minutes" => 0,
        "delta_finish_days" => 0
      },
      attrs
    )
  end

  defp text(diff, names \\ %{}) do
    render_component(&UformComponents.diff_list/1, diff: diff, names: names)
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.replace(~r/\s+/u, " ")
  end

  test "the same steps with moved hours say the estimates changed" do
    text = text(diff(%{"delta_minutes" => -162, "delta_finish_days" => -3}))

    assert text =~ "Same steps in the same order; their estimates changed."
    assert text =~ "of study"
    # a reading carries a plain copy for screen readers beside its styled one
    assert text =~ "of study, finish "
    assert text =~ "3 days sooner"
  end

  test "the same steps and the same hours say only that" do
    text = text(diff(%{}))

    assert text =~ "Same steps in the same order."
    refute text =~ "estimates changed"
    assert text =~ "no change in study time, same finish date"
  end

  test "a moved step is said to have moved in the order" do
    text = text(diff(%{"moved" => [%{"key" => "linux", "to" => 2}]}), %{"linux" => "Linux"})

    assert text =~ "Moved in the order"
    assert text =~ "Linux to working"
  end

  test "an earlier version is a filled point, the active one cool" do
    assigns = %{}

    doc =
      rendered_to_string(~H"""
      <UformComponents.timeline id="t">
        <:item id="v2" state={:active}>Version 2</:item>
        <:item id="v1" state={:superseded}>Version 1</:item>
      </UformComponents.timeline>
      """)
      |> LazyHTML.from_fragment()

    assert doc |> LazyHTML.query("#v2 .bg-cool") |> Enum.count() == 1
    assert doc |> LazyHTML.query("#v1 .bg-line-strong.size-1\\.5") |> Enum.count() == 1
    # never hollow
    assert doc |> LazyHTML.query("#v1 .border-line-strong") |> Enum.count() == 0
  end
end
