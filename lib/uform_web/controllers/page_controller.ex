defmodule UformWeb.PageController do
  use UformWeb, :controller

  alias Uform.Demo
  alias Uform.Skills.{Catalog, Graph}
  alias UformWeb.PlanText

  def home(conn, _params) do
    # The page shows the demo persona's real plan, so its figures and order
    # are the planner's (and the demo's), never typed into the template.
    {:ok, page} = Demo.landing(Date.utc_today())

    render(conn, :home,
      page_title: "Learning paths for developers",
      page: page,
      names: Catalog.dev() |> Graph.new() |> PlanText.names()
    )
  end
end
