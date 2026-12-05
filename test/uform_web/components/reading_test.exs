defmodule UformWeb.ReadingTest do
  @moduledoc """
  The shared `reading/1` (docs/design.md, Type): a measured value set to
  read as one figure, with its text unchanged for screen readers and tests.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp doc(assigns),
    do: render_component(&UformComponents.reading/1, assigns) |> LazyHTML.from_fragment()

  defp text(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.text()

  test "a duration keeps Format.duration's text, its point closed up" do
    reading = doc(minutes: 384)

    assert LazyHTML.text(reading) == "6.4 h"
    assert text(reading, ".font-mono") == "6.4 h"
    assert text(reading, ".tracking-point") == "6."
    assert text(reading, ".font-sans") == " "
  end

  test "whole hours and minutes read as Format writes them" do
    assert doc(minutes: 120) |> LazyHTML.text() == "2 h"
    assert doc(minutes: 45) |> LazyHTML.text() == "45 min"
    assert doc(minutes: 120) |> LazyHTML.query(".tracking-point") |> Enum.empty?()
  end

  test "fixed keeps one decimal on every hour count, so a column lines up" do
    assert doc(minutes: 660, fixed: true) |> LazyHTML.text() == "11.0 h"
    assert doc(minutes: 45, fixed: true) |> LazyHTML.text() == "45 min"
  end

  test "any other reading sets every space in the body face" do
    reading = doc(text: "Thu 1 Apr 2027")

    assert LazyHTML.text(reading) == "Thu 1 Apr 2027"
    assert reading |> LazyHTML.query(".font-sans") |> Enum.count() == 3
  end
end
