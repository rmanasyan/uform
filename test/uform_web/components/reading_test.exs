defmodule UformWeb.ReadingTest do
  @moduledoc """
  The shared `reading/1` (docs/design.md, Type): a measured value set as one
  figure, its unit quieter after a no-break space. Its styled runs are hidden
  from screen readers, which read one plain copy ("6.4 h") instead.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp doc(assigns),
    do: render_component(&UformComponents.reading/1, assigns) |> LazyHTML.from_fragment()

  defp text(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.text()

  # What a sighted reader sees, and what a screen reader reads.
  defp seen(doc), do: text(doc, "[aria-hidden=true]")
  defp read(doc), do: text(doc, ".sr-only")

  @nbsp "\u00A0"

  test "a duration keeps Format.duration's figure, its unit set apart and quieter" do
    reading = doc(minutes: 384)

    assert seen(reading) == "6.4" <> @nbsp <> "h"
    assert read(reading) == "6.4 h"
    assert text(reading, ".reading-unit") == @nbsp <> "h"
    assert reading |> LazyHTML.query("[data-reading].tabular-nums") |> Enum.count() == 1
  end

  test "whole hours and minutes read as Format writes them" do
    assert doc(minutes: 120) |> read() == "2 h"
    assert doc(minutes: 45) |> read() == "45 min"
    assert doc(minutes: 45) |> text(".reading-unit") == @nbsp <> "min"
  end

  test "fixed keeps one decimal on every hour count, so a column lines up" do
    assert doc(minutes: 660, fixed: true) |> read() == "11.0 h"
    assert doc(minutes: 45, fixed: true) |> read() == "45 min"
  end

  test "any other reading is its text, with no unit" do
    reading = doc(text: "Thu 1 Apr 2027")

    assert seen(reading) == "Thu 1 Apr 2027"
    assert read(reading) == "Thu 1 Apr 2027"
    assert reading |> LazyHTML.query(".reading-unit") |> Enum.empty?()
  end

  test "a screen reader reads one plain copy, not the styled runs" do
    reading = doc(minutes: 1722)

    assert reading |> LazyHTML.query(".sr-only") |> Enum.count() == 1
    assert read(reading) == "28.7 h"
    assert reading |> LazyHTML.query("[aria-hidden=true] .reading-unit") |> Enum.count() == 1
  end

  test "inside a container's own plain copy it adds none" do
    reading = doc(minutes: 384, sr: false)

    assert LazyHTML.text(reading) == "6.4" <> @nbsp <> "h"
    assert reading |> LazyHTML.query(".sr-only, [aria-hidden]") |> Enum.empty?()
  end
end
