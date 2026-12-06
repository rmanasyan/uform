defmodule UformWeb.PickerStatesTest do
  @moduledoc """
  The error and hover states the custom controls owe a form (docs/design.md,
  Components): a level picker or day picker with errors is marked invalid,
  takes the danger edge and points at its message; the checkbox has a hover.
  """
  use ExUnit.Case, async: true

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
end
