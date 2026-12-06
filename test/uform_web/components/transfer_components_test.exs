defmodule UformWeb.TransferComponentsTest do
  @moduledoc """
  The transfer, said the same way on Gaps and Path: the saving in cool,
  the skill it came from in amber, a skipped step's reason split around
  them, and the struck baseline as a reading.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias UformWeb.UformComponents

  defp doc(component, assigns),
    do: component |> render_component(assigns) |> LazyHTML.from_fragment()

  test "transfer_phrase/1 puts the saving in cool inside the amber phrase" do
    doc = doc(&UformComponents.transfer_phrase/1, discount: 0.35, from: "React.js")

    assert doc |> LazyHTML.query(".text-primary") |> LazyHTML.text() =~ "from React.js"
    assert doc |> LazyHTML.query(".text-primary .text-cool .sr-only") |> LazyHTML.text() == "−35%"
  end

  test "transfer_phrase/1 says nothing without a saving" do
    assert render_component(&UformComponents.transfer_phrase/1, discount: 0.0, from: "Docker")
           |> String.trim() == ""
  end

  test "why_skipped/1 keeps a leading transfer's colours and the rest of the reason" do
    doc =
      doc(&UformComponents.why_skipped/1,
        reason: {:transfer, 0.5, "React.js", " leaves under 30 min."}
      )

    assert doc |> LazyHTML.query(".text-cool") |> Enum.count() == 1
    assert LazyHTML.text(doc) =~ "from React.js leaves under 30 min."
  end

  test "why_skipped/1 shows any other reason as it is, or says it isn't scheduled" do
    assert doc(&UformComponents.why_skipped/1, reason: "You skipped it.") |> LazyHTML.text() =~
             "You skipped it."

    assert doc(&UformComponents.why_skipped/1, reason: {:text, "You skipped it."})
           |> LazyHTML.text() =~ "You skipped it."

    assert doc(&UformComponents.why_skipped/1, []) |> LazyHTML.text() =~ "Not scheduled"
  end

  test "struck/1 reads as the baseline it replaces" do
    doc = doc(&UformComponents.struck/1, minutes: 840)

    assert doc |> LazyHTML.query(".reading-struck .sr-only") |> LazyHTML.text() == "14 h"
    assert LazyHTML.text(doc) =~ "instead of"
  end
end
