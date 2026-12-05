defmodule UformWeb.PageController do
  use UformWeb, :controller

  def home(conn, _params) do
    render(conn, :home, page_title: "Learning paths for developers")
  end
end
