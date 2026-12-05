defmodule UformWeb.PageController do
  use UformWeb, :controller

  alias Uform.Demo
  alias Uform.Planning.Outcome
  alias UformWeb.PageHTML

  def home(conn, _params) do
    # The hero shows the demo persona's real plan, so its figures and order
    # are the planner's (and the demo's), never typed into the template.
    {:ok, %Outcome{plan: plan}} = Demo.plan(Date.utc_today())

    render(conn, :home, page_title: "Learning paths for developers", hero: PageHTML.hero(plan))
  end
end
