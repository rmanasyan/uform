defmodule UformWeb.ShellLive do
  @moduledoc """
  Temporary stand-in for the M3 section screens while they are built
  (docs/plans: M3). Each screen task replaces its route with the real
  LiveView; the last one deletes this module.
  """
  use UformWeb, :live_view

  @titles %{today: "Today", path: "Path", gaps: "Gaps", progress: "Progress", profile: "Profile"}

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: Map.fetch!(@titles, socket.assigns.live_action))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={@live_action}>
      <.header>{@page_title}</.header>
      <.empty_state title="Being built" icon="hero-wrench-screwdriver">
        This screen arrives during milestone M3.
      </.empty_state>
    </Layouts.app>
    """
  end
end
