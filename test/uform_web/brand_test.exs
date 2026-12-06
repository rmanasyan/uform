defmodule UformWeb.BrandTest do
  @moduledoc """
  Guards the uform brand (docs/design.md § Brand, D9): the icons the root
  layout links, and the wordmark, whose "u" is set apart by colour alone and
  whose link reads "uform" to a screen reader.
  """
  use UformWeb.ConnCase, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest

  alias UformWeb.Layouts

  describe "icons" do
    test "serves the icons", %{conn: conn} do
      svg = get(conn, "/favicon.svg")
      assert svg.status == 200
      assert [content_type] = get_resp_header(svg, "content-type")
      assert String.starts_with?(content_type, "image/svg+xml")

      assert get(build_conn(), "/apple-touch-icon.png").status == 200
    end

    test "the root layout links the icons", %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

      assert count(doc, ~s(link[rel="icon"][href="/favicon.svg"][type="image/svg+xml"])) == 1
      assert count(doc, ~s(link[rel="icon"][href="/favicon.ico"])) == 1
      assert count(doc, ~s(link[rel="apple-touch-icon"][href="/apple-touch-icon.png"])) == 1
      # Light only: one theme-color, the canvas, for every system theme.
      assert count(doc, ~s(meta[name="theme-color"])) == 1

      assert count(doc, ~s{meta[name="theme-color"][content="#{canvas_token()}"]:not([media])}) ==
               1
    end
  end

  describe "wordmark/1" do
    test "the wordmark reads uform with the u set apart by colour only" do
      assigns = %{}
      doc = rendered_to_string(~H"<Layouts.wordmark />") |> LazyHTML.from_fragment()

      assert doc |> LazyHTML.text() |> String.trim() |> String.starts_with?("uform")

      [u] = Enum.filter(LazyHTML.query(doc, "span"), &(String.trim(LazyHTML.text(&1)) == "u"))
      assert "text-primary" in classes(u)

      # No tile, box or duplicate: colour is the only thing that sets the u apart.
      all_classes =
        Enum.flat_map(doc, &classes/1) ++ Enum.flat_map(LazyHTML.query(doc, "*"), &classes/1)

      refute Enum.any?(
               all_classes,
               &String.starts_with?(&1, ["bg-", "border", "rounded", "ring-", "shadow"])
             )

      refute "sr-only" in all_classes
    end

    test "the wordmark ends on an ink full stop that screen readers skip" do
      assigns = %{}
      doc = rendered_to_string(~H"<Layouts.wordmark />") |> LazyHTML.from_fragment()

      assert doc |> LazyHTML.text() |> String.trim() == "uform."
      assert "font-brand" in classes(Enum.at(doc, 0))

      [stop] = LazyHTML.query(doc, ~s(span[aria-hidden="true"])) |> Enum.to_list()
      assert LazyHTML.text(stop) == "."
      refute "text-primary" in classes(stop)
    end
  end

  describe "the top bar's home link" do
    test "the wordmark link is named uform", %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
      link = LazyHTML.query(doc, "header a#home-link")

      assert Enum.count(link) == 1
      assert count(link, ".sr-only") == 0
      refute LazyHTML.attribute(link, "aria-label") |> Enum.any?()

      assert link
             |> LazyHTML.text()
             |> String.replace(~r/\s/u, "")
             |> String.starts_with?("uform")

      # What a screen reader names it: the text without the hidden stop.
      hidden = link |> LazyHTML.query(~s([aria-hidden="true"])) |> LazyHTML.text()
      named = link |> LazyHTML.text() |> String.replace(~r/\s/u, "")
      assert String.replace_suffix(named, hidden, "") == "uform"
    end
  end

  # The canvas token, as the @theme block in app.css sets it.
  defp canvas_token do
    css = File.read!(Path.expand("../../assets/css/app.css", __DIR__))
    [_, theme] = String.split(css, "@theme {", parts: 2)
    [hex] = Regex.run(~r/--color-canvas:\s*(#[0-9a-f]{6})/i, theme, capture: :all_but_first)
    hex
  end

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()

  defp classes(node) do
    node |> LazyHTML.attribute("class") |> Enum.flat_map(&String.split/1)
  end
end
