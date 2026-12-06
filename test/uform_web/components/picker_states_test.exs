defmodule UformWeb.PickerStatesTest do
  @moduledoc """
  The error and hover states the custom controls owe a form (docs/design.md,
  Components): a level picker or day picker with errors is marked invalid,
  takes the danger edge and points at its message; the checkbox has a hover.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest

  alias UformWeb.{CoreComponents, UformComponents}

  defp doc(component, assigns),
    do: component |> render_component(assigns) |> LazyHTML.from_fragment()

  # A form field that has been used (its params hold no "_unused_" key),
  # with one error.
  defp used_field(name, value, errors) do
    form = Phoenix.Component.to_form(%{Atom.to_string(name) => value}, as: :p, errors: errors)
    form[name]
  end

  describe "level_picker/1" do
    test "with errors, the group is invalid, edged in danger and described" do
      doc =
        doc(&UformComponents.level_picker/1,
          id: "lp",
          name: "level",
          value: "9",
          errors: ["must be between 0 and 4"]
        )

      group = LazyHTML.query(doc, "#lp")
      assert LazyHTML.attribute(group, "aria-invalid") == ["true"]
      assert LazyHTML.attribute(group, "aria-describedby") == ["lp-error-0"]
      assert doc |> LazyHTML.query("#lp-error-0") |> LazyHTML.text() =~ "between 0 and 4"

      [label | _] = doc |> LazyHTML.query("#lp label") |> Enum.to_list()
      classes = label |> LazyHTML.attribute("class") |> hd() |> String.split()
      assert "group-aria-invalid/picker:border-danger" in classes
    end

    test "takes a used field's errors" do
      field = used_field(:level, "9", level: {"must be between 0 and 4", []})
      doc = doc(&UformComponents.level_picker/1, id: "lp", field: field)

      assert doc |> LazyHTML.query("#lp") |> LazyHTML.attribute("aria-invalid") == ["true"]
    end

    test "without errors, it is neither invalid nor described" do
      group =
        doc(&UformComponents.level_picker/1, id: "lp", name: "level", value: "2")
        |> LazyHTML.query("#lp")

      assert LazyHTML.attribute(group, "aria-invalid") == []
      assert LazyHTML.attribute(group, "aria-describedby") == []
    end
  end

  test "day_picker/1 with errors marks every day invalid and points at the message" do
    field = used_field(:study_days, [], study_days: {"must include at least one day", []})
    doc = doc(&UformComponents.day_picker/1, id: "days", field: field)

    days = LazyHTML.query(doc, "input[type=checkbox]")
    assert days |> LazyHTML.attribute("aria-invalid") |> Enum.uniq() == ["true"]
    assert days |> LazyHTML.attribute("aria-describedby") |> Enum.uniq() == ["days-error-0"]
    assert doc |> LazyHTML.query("#days-error-0") |> LazyHTML.text() =~ "at least one day"
  end

  test "the checkbox darkens its accent under the pointer" do
    [checkbox] =
      doc(&CoreComponents.input/1,
        id: "remind",
        name: "remind",
        type: "checkbox",
        label: "Remind"
      )
      |> LazyHTML.query("input[type=checkbox]")
      |> Enum.to_list()

    classes = checkbox |> LazyHTML.attribute("class") |> hd() |> String.split()
    assert "enabled:hover:accent-(--color-primary-hover)" in classes
  end

  test "level_picker/1 compact sets the word alone on a 32 px chip, 44 on phones" do
    doc =
      doc(&UformComponents.level_picker/1, id: "lp", name: "level", value: "2", size: "compact")

    assert doc |> LazyHTML.query("#lp.flex") |> Enum.count() == 1
    assert doc |> LazyHTML.query("#lp label span[aria-hidden=true]") |> Enum.empty?()

    [label | _] = doc |> LazyHTML.query("#lp label") |> Enum.to_list()
    classes = label |> LazyHTML.attribute("class") |> hd() |> String.split()
    assert "h-8" in classes and "max-sm:h-11" in classes and "flex-auto" in classes
  end

  test "day_picker/1 lays the week out in seven columns" do
    field = Phoenix.Component.to_form(%{"study_days" => [1, 2]}, as: :p)[:study_days]
    doc = doc(&UformComponents.day_picker/1, id: "days", field: field)

    assert doc |> LazyHTML.query("#days .grid-cols-7 label") |> Enum.count() == 7
  end

  test "input/1 with inline_errors false leaves the message to the caller, still described" do
    doc =
      doc(&CoreComponents.input/1,
        id: "years",
        name: "years",
        type: "number",
        value: "-2",
        errors: ["Years can't be negative."],
        inline_errors: false
      )

    input = LazyHTML.query(doc, "input#years")
    assert LazyHTML.attribute(input, "aria-invalid") == ["true"]
    assert LazyHTML.attribute(input, "aria-describedby") == ["years-error-0"]
    assert doc |> LazyHTML.query("#years-error-0") |> Enum.empty?()
  end

  describe "sheet/1" do
    defp sheet_doc do
      assigns = %{}

      ~H"""
      <UformComponents.sheet id="s">
        <:title>Remove it?</:title>
        Body
      </UformComponents.sheet>
      """
      |> Phoenix.LiveViewTest.rendered_to_string()
      |> LazyHTML.from_fragment()
    end

    test "sits above the flash toasts" do
      classes = sheet_doc() |> LazyHTML.query("#s") |> LazyHTML.attribute("class") |> hd()
      assert classes =~ "z-[60]"
    end

    test "scrolls an inner box out of the tab order, never the focus trap's own box" do
      doc = sheet_doc()

      container = doc |> LazyHTML.query("#s-container") |> LazyHTML.attribute("class") |> hd()
      refute container =~ "overflow-y-auto"

      scroll = LazyHTML.query(doc, "#s-container #s-scroll")
      assert LazyHTML.attribute(scroll, "tabindex") == ["-1"]
      assert scroll |> LazyHTML.attribute("class") |> hd() =~ "overflow-y-auto"
    end
  end
end
