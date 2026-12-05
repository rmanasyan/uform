defmodule UformWeb.ControlStatesTest do
  @moduledoc """
  States the shared controls owe every screen (docs/design.md, Components):
  an errored field is marked and points at its message, a sheet returns
  focus to what opened it, and a button shows that it's loading.

  JS commands don't run in these tests, so they read the commands a
  control carries.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias UformWeb.{CoreComponents, UformComponents}

  describe "input/1 with an error" do
    test "is marked invalid and described by its message" do
      doc =
        render_component(&CoreComponents.input/1,
          id: "weekly",
          name: "weekly",
          value: "0",
          label: "Minutes per week",
          errors: ["must be greater than 0"]
        )
        |> LazyHTML.from_fragment()

      input = LazyHTML.query(doc, "input#weekly")
      assert LazyHTML.attribute(input, "aria-invalid") == ["true"]
      assert LazyHTML.attribute(input, "aria-describedby") == ["weekly-error-0"]
      assert doc |> LazyHTML.query("#weekly-error-0") |> LazyHTML.text() =~ "greater than 0"
    end

    test "takes the danger edge from aria-invalid, which outranks the base edge" do
      classes = CoreComponents.control_class() |> Enum.join(" ") |> String.split()

      assert "aria-invalid:border-danger" in classes
      assert "aria-invalid:hover:border-danger" in classes
    end

    test "without an error it is neither invalid nor described" do
      input =
        render_component(&CoreComponents.input/1, id: "weekly", name: "weekly", value: "300")
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("input#weekly")

      assert LazyHTML.attribute(input, "aria-invalid") == []
      assert LazyHTML.attribute(input, "aria-describedby") == []
    end
  end

  describe "sheet/1" do
    test "opening remembers what had focus, closing returns it" do
      assert [{"push_focus", %{to: ":focus"}} | _] = js_ops(UformComponents.show_sheet("s"))

      assert {"focus_first", %{to: "#s-content"}} =
               List.last(js_ops(UformComponents.show_sheet("s")))

      assert {"pop_focus", _} = List.last(js_ops(UformComponents.hide_sheet("s")))
    end

    test "a sheet the server shows opens with the same focus memory" do
      assigns = %{}

      [mounted] =
        rendered_to_string(~H"""
        <UformComponents.sheet id="s" show>
          <:title>Add a skill</:title>
          Body
        </UformComponents.sheet>
        """)
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#s")
        |> LazyHTML.attribute("phx-mounted")

      assert [["push_focus", %{"to" => ":focus"}] | _] = Jason.decode!(mounted)
    end
  end

  test "button/1 carries a turning arrow that shows only while loading" do
    [spinner] =
      render_component(&CoreComponents.button/1, inner_block: [], variant: "primary")
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(".hero-arrow-path-mini")
      |> Enum.to_list()

    classes = spinner |> LazyHTML.attribute("class") |> hd() |> String.split()
    assert "hidden" in classes
    assert "phx-click-loading:inline-block" in classes
    assert LazyHTML.attribute(spinner, "aria-hidden") == ["true"]
  end

  defp js_ops(%Phoenix.LiveView.JS{ops: ops}),
    do: Enum.map(ops, fn [kind, args] -> {kind, args} end)
end
