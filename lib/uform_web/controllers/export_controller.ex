defmodule UformWeb.ExportController do
  @moduledoc """
  Downloads of the learner's plan (D8): the `.ics` calendar and the
  Markdown checklist, both rendered from the same derived schedule Path
  shows, at the selected pace.

  Params are untrusted: `"today"` is the browser's local date, checked by
  `UformWeb.LocalDate.from_param/2`, and `"at"`, the time each study day's
  sessions start in the calendar, must be one of `UformWeb.Exports.Ics.times/0`
  (anything else means 08:30). A learner with no plan yet is sent to Path.
  """
  use UformWeb, :controller

  alias Uform.{Paths, Profiles}
  alias UformWeb.Exports.{Ics, Markdown}
  alias UformWeb.{LocalDate, PlanText}

  @doc "The plan as `uform-plan.ics`: one event per study day."
  @spec calendar(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def calendar(conn, params) do
    case Paths.progress(conn.assigns.current_scope, today(params)) do
      {:ok, progress} ->
        body =
          Ics.from_progress(progress,
            start: Ics.start(params["at"]),
            stamp: DateTime.utc_now(:second),
            url: url(~p"/today")
          )

        send_download(conn, {:binary, body},
          filename: "uform-plan.ics",
          content_type: "text/calendar",
          charset: "utf-8"
        )

      {:error, _missing} ->
        build_first(conn)
    end
  end

  @doc "The plan as `uform-plan.md`: the goal and its steps as a checklist."
  @spec markdown(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def markdown(conn, params) do
    scope = conn.assigns.current_scope
    today = today(params)

    case Paths.progress(scope, today) do
      {:ok, progress} ->
        profile = Profiles.get_profile(scope)

        body =
          Markdown.from_progress(progress, today,
            goal_title: profile.active_goal.title,
            deadline: profile.deadline,
            names: PlanText.names(Profiles.graph(scope))
          )

        send_download(conn, {:binary, body},
          filename: "uform-plan.md",
          content_type: "text/markdown",
          charset: "utf-8"
        )

      {:error, _missing} ->
        build_first(conn)
    end
  end

  defp today(params), do: LocalDate.from_param(params["today"], Date.utc_today())

  defp build_first(conn) do
    conn
    |> put_flash(:error, "Build your path first.")
    |> redirect(to: ~p"/path")
  end
end
