defmodule UformWeb.PageControllerTest do
  use UformWeb.ConnCase

  alias Uform.Accounts.Scope
  alias Uform.{AccountsFixtures, Demo, Paths}
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.{Format, PlanText}

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Try the demo"
  end

  describe "the hero" do
    test "shows the demo plan's steps in path order, a prerequisite before what needs it",
         %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

      ids = doc |> LazyHTML.query("#hero-path [id^=hero-step-]") |> LazyHTML.attribute("id")

      assert ids == [
               "hero-step-elixir",
               "hero-step-phoenix",
               "hero-step-liveview",
               "hero-step-fp"
             ]
    end

    test "the hero figures match the demo plan", %{conn: conn} do
      {:ok, guest} = Demo.start(Date.utc_today())
      steps = Paths.active_path(Scope.for_user(guest)).steps
      step = fn key -> Enum.find(steps, &(&1.skill_key == key)) end
      names = Catalog.dev() |> Graph.new() |> PlanText.names()

      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
      text = fn id -> doc |> LazyHTML.query("#" <> id) |> LazyHTML.text() |> squish() end

      for key <- ~w(elixir phoenix liveview) do
        s = step.(key)
        row = text.("hero-step-" <> key)
        assert row =~ "#{s.position} #{s.name}"
        assert row =~ Format.duration(s.est_minutes)
      end

      liveview = step.("liveview")
      lead = text.("hero-step-liveview")
      assert lead =~ Format.duration(liveview.base_minutes)
      assert lead =~ "#{Format.discount(liveview.discount)} from React.js"

      assert text.("hero-step-phoenix") =~
               "#{Format.discount(step.("phoenix").discount)} from Next.js"

      fp = step.("functional-programming")
      assert fp.status == :skipped
      assert text.("hero-step-fp") =~ PlanText.skipped_reason(fp, names)

      total = steps |> Enum.reject(&(&1.status == :skipped)) |> Enum.sum_by(& &1.est_minutes)
      assert text.("hero-path") =~ Format.duration(total)
    end

    test "offers the demo and sign-up to a visitor", %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query("#hero form#demo-form #try-demo") |> Enum.count() == 1

      assert doc
             |> LazyHTML.query(~s(#hero a[href="/users/register"]))
             |> LazyHTML.text()
             |> squish() == "Sign up"

      assert doc |> LazyHTML.query("#continue") |> Enum.count() == 0
    end

    test "sends a signed-in visitor to today's session", %{conn: conn} do
      conn = conn |> log_in_user(AccountsFixtures.user_fixture()) |> get(~p"/")
      doc = conn |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query(~s(#hero a#continue[href="/today"])) |> Enum.count() == 1
      assert doc |> LazyHTML.query("#demo-form") |> Enum.count() == 0
    end
  end

  defp squish(text), do: text |> String.split() |> Enum.join(" ")
end
