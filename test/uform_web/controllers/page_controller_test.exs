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

    # The hero is Alex's plan before the change-course panel drops Docker:
    # the demo's version 1, which the guest's version 2 replans.
    test "the hero figures match the demo plan", %{conn: conn} do
      {:ok, guest} = Demo.start(Date.utc_today())

      steps =
        guest
        |> Scope.for_user()
        |> Paths.list_versions()
        |> Enum.find(&(&1.version == 1))
        |> Uform.Repo.preload(:steps)
        |> Map.fetch!(:steps)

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
      # a reading keeps one decimal, so the struck 11 h baseline reads "11.0 h"
      assert lead =~ "#{hours(liveview.base_minutes)} h"
      assert lead =~ "#{Format.discount(liveview.discount)} from React.js"

      assert text.("hero-step-phoenix") =~
               "#{Format.discount(step.("phoenix").discount)} from Next.js"

      fp = step.("functional-programming")
      assert fp.status == :skipped
      assert text.("hero-step-fp") =~ PlanText.skipped_reason(fp, names)

      total = steps |> Enum.reject(&(&1.status == :skipped)) |> Enum.sum_by(& &1.est_minutes)
      assert text.("hero-path") =~ Format.duration(total)
    end

    test "names the steps it leaves out between the ones it shows", %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
      rows = doc |> LazyHTML.query("#hero-path ol > li") |> Enum.map(&squish(LazyHTML.text(&1)))

      assert [_elixir, "ExUnit and OTP", _phoenix, "Ecto", _liveview] = rows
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

  describe "the panels" do
    test "show the demo plan's savings, goal, week and a real replan", %{conn: conn} do
      today = Date.utc_today()
      {:ok, outcome} = Demo.plan(today)
      {:ok, dropped} = Demo.plan(today, ["docker"])
      {:ok, steady} = outcome.paces.steady
      {:ok, steady_dropped} = dropped.paces.steady

      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
      text = fn sel -> doc |> LazyHTML.query(sel) |> LazyHTML.text() |> squish() end

      ids = doc |> LazyHTML.query("#how [id^=bento-transfer-]") |> LazyHTML.attribute("id")

      assert ids ==
               ~w(bento-transfer-liveview bento-transfer-exunit bento-transfer-phoenix bento-transfer-ecto)

      assert text.("#bento-transfer-exunit") =~ "−34% from Jest"

      assert text.("#bento-goal") =~ "Elixir Backend Developer"
      assert text.("#bento-goal") =~ "React.js expert"

      assert text.("#bento-week") =~ "3 sessions of 20 min a day"
      assert text.("#bento-week") =~ "Finish " <> Format.date(steady.finish_on, today)

      days = Date.diff(steady_dropped.finish_on, steady.finish_on)
      assert text.("#bento-change") =~ "Alex drops Docker"
      assert text.("#bento-diff") =~ Format.days_shift(days)
      assert text.("#bento-diff") =~ "Docker to working"
    end
  end

  describe "the close" do
    test "ends a visitor's page on the demo", %{conn: conn} do
      doc = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

      assert doc
             |> LazyHTML.query(
               ~s(#close form#close-demo-form[action="/demo"] input[data-local-date])
             )
             |> Enum.count() == 1

      assert doc |> LazyHTML.query("#close #close-try-demo") |> Enum.count() == 1
    end

    test "sends a signed-in visitor to today's session", %{conn: conn} do
      conn = conn |> log_in_user(AccountsFixtures.user_fixture()) |> get(~p"/")
      doc = conn |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query(~s(#close a#close-continue[href="/today"])) |> Enum.count() ==
               1

      assert doc |> LazyHTML.query("#close-demo-form") |> Enum.count() == 0
    end

    test "keeps tab-bar room only for a signed-in visitor", %{conn: conn} do
      classes = fn conn ->
        conn
        |> get(~p"/")
        |> html_response(200)
        |> LazyHTML.from_document()
        |> LazyHTML.query("main#main")
        |> LazyHTML.attribute("class")
        |> hd()
        |> String.split()
      end

      refute "pb-28" in classes.(conn)
      assert "pb-28" in classes.(log_in_user(conn, AccountsFixtures.user_fixture()))
    end
  end

  defp hours(minutes), do: :erlang.float_to_binary(round(minutes / 6) / 10, decimals: 1)

  defp squish(text), do: text |> String.split() |> Enum.join(" ")
end
