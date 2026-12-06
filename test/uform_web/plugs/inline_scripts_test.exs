defmodule UformWeb.Plugs.InlineScriptsTest do
  @moduledoc """
  What the CSP's script-src has to allow, checked on the pages themselves
  (M3.5 fix wave, S14): the landing page and Log in, whose colocated hook
  is bundled into app.js rather than inlined, carry no inline script at
  all, and every script they load comes from the app's own origin.
  """
  use UformWeb.ConnCase, async: true

  for path <- ["/", "/users/log-in"] do
    test "#{path} carries no inline script and loads only its own", %{conn: conn} do
      doc = conn |> get(unquote(path)) |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query("script:not([src])") |> Enum.count() == 0
      # the colocated hook's source never reaches the page
      refute doc |> LazyHTML.text() =~ "MirrorEmail"

      srcs = doc |> LazyHTML.query("script[src]") |> LazyHTML.attribute("src")
      assert srcs != []
      assert Enum.all?(srcs, &String.starts_with?(&1, "/assets/"))
    end
  end
end
