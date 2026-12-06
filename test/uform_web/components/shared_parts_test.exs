defmodule UformWeb.SharedPartsTest do
  @moduledoc """
  The parts the screens share instead of copying (M3.5 fix wave, S12, S13
  and N2): the text link, the ledger rows' skeleton, one error id format,
  which every input type honours `inline_errors` with, and a skill chip
  that reads its level as the word it shows.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Uform.Profiles.ProfileSkill
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.{CoreComponents, UformComponents}

  defp doc(component, assigns),
    do: component |> render_component(assigns) |> LazyHTML.from_fragment()

  test "text_link/1 is a link that goes where it says, live or plain" do
    inner = [%{inner_block: fn _, _ -> "See the whole path" end}]

    plain =
      doc(&CoreComponents.text_link/1,
        href: "/path",
        id: "see",
        "aria-describedby": "why",
        inner_block: inner
      )

    a = LazyHTML.query(plain, "a#see[href='/path'][aria-describedby=why]")
    assert Enum.count(a) == 1
    assert a |> LazyHTML.text() |> String.trim() == "See the whole path"
    assert plain |> LazyHTML.query("[data-phx-link]") |> Enum.empty?()

    live = doc(&CoreComponents.text_link/1, navigate: "/path", id: "go", inner_block: inner)

    assert live |> LazyHTML.query("a#go[href='/path'][data-phx-link=redirect]") |> Enum.count() ==
             1
  end

  test "skeleton_rows/1 draws the rows it is asked for, in the loaded rows' shape" do
    rows = doc(&UformComponents.skeleton_rows/1, count: 3, aside: :date, marker: false)
    parts = fn rows, part -> rows |> LazyHTML.query("[data-part=#{part}]") |> Enum.count() end

    assert rows |> LazyHTML.query("[data-skeleton=row]") |> Enum.count() == 3
    assert parts.(rows, "marker") == 0
    assert parts.(rows, "line") == 6
    assert parts.(rows, "date") == 3
    assert parts.(rows, "hours") == 0

    full = doc(&UformComponents.skeleton_rows/1, count: 2, remove: true)
    assert parts.(full, "marker") == 2
    assert parts.(full, "hours") == 2
    assert parts.(full, "remove") == 2

    assert doc(&UformComponents.skeleton_rows/1, count: 0) |> Enum.empty?()
  end

  test "skill_chip/1 says its level as the word it shows" do
    text =
      doc(&UformComponents.skill_chip/1, name: "React.js", level: 4)
      |> LazyHTML.text()
      |> String.split()
      |> Enum.join(" ")

    assert text == "React.js expert"
  end

  test "error_id/2 is the id a field points at" do
    assert CoreComponents.error_id("years-elixir", 0) == "years-elixir-error-0"
  end

  test "inline_errors={false} leaves every input type's messages to the caller" do
    for type <- ~w(text select textarea checkbox) do
      assigns = [
        id: "f",
        name: "f",
        type: type,
        value: "",
        options: [],
        errors: ["Pick one."],
        inline_errors: false
      ]

      field = doc(&CoreComponents.input/1, assigns)
      assert field |> LazyHTML.query("#f-error-0") |> Enum.empty?(), type
      assert field |> LazyHTML.query("[aria-describedby=f-error-0]") |> Enum.count() == 1, type

      shown = doc(&CoreComponents.input/1, Keyword.put(assigns, :inline_errors, true))
      assert shown |> LazyHTML.query("#f-error-0") |> Enum.count() == 1, type
    end
  end

  test "a skill's negative years reads as what to fix, from the changeset" do
    changeset =
      ProfileSkill.changeset(
        %ProfileSkill{},
        %{"skill_key" => "elixir", "level" => 2, "years" => -1},
        Graph.new(Catalog.dev())
      )

    assert {"Years can't be negative.", _opts} = changeset.errors[:years]
  end
end
