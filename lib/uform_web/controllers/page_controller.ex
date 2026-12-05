defmodule UformWeb.PageController do
  use UformWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
