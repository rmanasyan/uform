defmodule UformWeb.PageController do
  use UformWeb, :controller

  alias Uform.Demo
  alias UformWeb.PageHTML

  # The skill the "Change course any time" panel drops: optional for the
  # goal, so dropping it is a change a learner would really make.
  @dropped ["docker"]

  def home(conn, _params) do
    # The page shows the demo persona's real plan, so its figures and order
    # are the planner's (and the demo's), never typed into the template.
    today = Date.utc_today()
    {:ok, outcome} = Demo.plan(today)
    {:ok, dropped} = Demo.plan(today, @dropped)

    render(conn, :home,
      page_title: "Learning paths for developers",
      page: PageHTML.page(outcome, dropped, today)
    )
  end
end
