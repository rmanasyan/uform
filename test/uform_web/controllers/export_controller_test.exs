defmodule UformWeb.ExportControllerTest do
  use UformWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import Uform.ProfilesFixtures

  alias Uform.{Paths, Profiles, Repo}
  alias Uform.Paths.PathStep
  alias UformWeb.{ExportController, PlanText}

  describe "with a generated path" do
    setup :register_and_log_in_user

    setup %{scope: scope} do
      today = Date.utc_today()
      path = path_fixture(scope, today)
      %{today: today, path: path}
    end

    test ".ics is a calendar download with one event per study day", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      conn = get(conn, ~p"/path/export.ics?#{[today: Date.to_iso8601(today)]}")

      body = response(conn, 200)
      assert get_resp_header(conn, "content-type") == ["text/calendar; charset=utf-8"]
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ~s(attachment; filename="uform-plan.ics")

      assert String.starts_with?(body, "BEGIN:VCALENDAR\r\n")
      {:ok, progress} = Paths.progress(scope, today)
      study_days = progress |> PlanText.selected_schedule() |> Map.fetch!(:sessions)
      study_days = study_days |> Enum.map(& &1.date) |> Enum.uniq()
      assert study_days != []
      assert event_count(body) == length(study_days)

      # every study day starts at the default time
      assert length(Regex.scan(~r/DTSTART:\d{8}T083000\r\n/, body)) == length(study_days)
      assert body =~ "Open #{url(~p"/today")}"
    end

    test ".ics starts each day's sessions at the chosen time", %{conn: conn} do
      body = conn |> get(~p"/path/export.ics?#{[at: "19:00"]}") |> response(200)

      assert body =~ ~r/DTSTART:\d{8}T190000\r\n/
      refute body =~ ~r/DTSTART:\d{8}T083000\r\n/
    end

    test ".ics ignores a time it doesn't offer", %{conn: conn} do
      body = conn |> get(~p"/path/export.ics?#{[at: "25:99"]}") |> response(200)

      assert body =~ ~r/DTSTART:\d{8}T083000\r\n/
      refute body =~ "T2599"
    end

    test ".ics ignores a nested time param", %{conn: conn} do
      body = conn |> get("/path/export.ics?at[]=19:00") |> response(200)

      assert body =~ ~r/DTSTART:\d{8}T083000\r\n/
    end

    test ".md is a Markdown download headed by the goal", %{conn: conn, scope: scope} do
      conn = get(conn, ~p"/path/export.md")

      body = response(conn, 200)
      assert get_resp_header(conn, "content-type") == ["text/markdown; charset=utf-8"]
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ~s(attachment; filename="uform-plan.md")

      assert String.starts_with?(body, "# ")
      assert body =~ "# #{Profiles.get_profile(scope).active_goal.title}\n"
      assert body =~ "- [ ] "

      # LiveView transfers from React.js, a known skill that isn't a step
      react = PlanText.names(Profiles.graph(scope))["reactjs"]
      assert body =~ "from #{react}\n"
      refute body =~ "from reactjs"
    end

    test "no study time gives a calendar with zero events, not a 500", %{
      conn: conn,
      scope: scope,
      today: today
    } do
      # The profile can't store empty study days (the changeset and the
      # `study_days_valid` check forbid it), but a day's share can round to
      # zero minutes: one minute a week over five days.
      {:ok, _profile} = Profiles.save_profile(scope, %{"weekly_minutes" => 1})
      {:ok, progress} = Paths.progress(scope, today)
      assert Enum.all?(Map.values(progress.paces), &(&1 == {:error, :no_study_time}))

      body = conn |> get(~p"/path/export.ics") |> response(200)
      assert String.starts_with?(body, "BEGIN:VCALENDAR\r\n")
      assert String.ends_with?(body, "END:VCALENDAR\r\n")
      assert event_count(body) == 0

      assert conn |> get(~p"/path/export.md") |> response(200) =~ "# "
    end

    test "a finished path gives a calendar with zero events", %{conn: conn, path: path} do
      Repo.update_all(from(s in PathStep, where: s.path_id == ^path.id and s.status == :pending),
        set: [status: :done, done_at: DateTime.utc_now(:second)]
      )

      body = conn |> get(~p"/path/export.ics") |> response(200)
      assert String.ends_with?(body, "END:VCALENDAR\r\n")
      assert event_count(body) == 0

      md = conn |> get(~p"/path/export.md") |> response(200)
      refute md =~ "- [ ] "
    end
  end

  describe "without a path" do
    setup :register_and_log_in_user

    test "no profile redirects to Path with a message", %{conn: conn} do
      for export <- [~p"/path/export.ics", ~p"/path/export.md"] do
        conn = get(conn, export)

        assert redirected_to(conn) == ~p"/path"
        assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Build your path first."
      end
    end

    test "a goal but no generated path redirects to Path with a message", %{
      conn: conn,
      scope: scope
    } do
      profile_fixture(scope)
      goal_fixture(scope)

      for export <- [~p"/path/export.ics", ~p"/path/export.md"] do
        conn = get(conn, export)

        assert redirected_to(conn) == ~p"/path"
        assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Build your path first."
      end
    end
  end

  test "a logged-out request goes to log in", %{conn: conn} do
    for export <- [~p"/path/export.ics", ~p"/path/export.md"] do
      assert conn |> get(export) |> redirected_to() == ~p"/users/log-in"
    end
  end

  test "times/0 offers 06:00 to 21:30 every 30 minutes" do
    times = ExportController.times()

    assert hd(times) == "06:00"
    assert List.last(times) == "21:30"
    assert length(times) == 32
    assert "08:30" in times
    assert "19:00" in times
    refute "19:15" in times
  end

  test "time/1 keeps an offered time and makes anything else 08:30" do
    assert ExportController.time("19:00") == "19:00"
    assert ExportController.time("25:99") == "08:30"
    assert ExportController.time(["19:00"]) == "08:30"
    assert ExportController.time(nil) == "08:30"
  end

  defp event_count(body), do: body |> String.split("BEGIN:VEVENT") |> length() |> Kernel.-(1)
end
