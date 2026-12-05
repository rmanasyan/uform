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
      # The browser chrome takes the page's canvas in each theme.
      [light, dark] = canvas_tokens()
      assert count(doc, ~s(meta[name="theme-color"])) == 2

      assert count(
               doc,
               ~s{meta[name="theme-color"][media="(prefers-color-scheme: light)"][content="#{light}"]}
             ) == 1

      assert count(
               doc,
               ~s{meta[name="theme-color"][media="(prefers-color-scheme: dark)"][content="#{dark}"]}
             ) == 1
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
    end
  end

  # The light canvas (in @theme) and the dark one (in [data-theme="dark"]).
  defp canvas_tokens do
    css = File.read!(Path.expand("../../assets/css/app.css", __DIR__))
    [_, dark_block] = String.split(css, ~s([data-theme="dark"] {), parts: 2)

    canvas =
      &(Regex.run(~r/--color-canvas:\s*(#[0-9a-f]{6})/i, &1, capture: :all_but_first) |> hd())

    [canvas.(css), canvas.(dark_block)]
  end

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()

  defp classes(node) do
    node |> LazyHTML.attribute("class") |> Enum.flat_map(&String.split/1)
  end
end
