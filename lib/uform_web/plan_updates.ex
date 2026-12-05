defmodule UformWeb.PlanUpdates do
  @moduledoc """
  Keeps a plan screen current: a connected LiveView subscribes to the
  user's profile and path changes (`Uform.Profiles.subscribe/1`,
  `Uform.Paths.subscribe/1`) and re-reads its data when one arrives.
  """

  alias Phoenix.LiveView.Socket
  alias Uform.{Paths, Profiles}

  @doc """
  Subscribes the LiveView process to `{:profile_changed, _}` and
  `{:path_changed, _}` for the socket's `current_scope`. Returns the socket,
  so it pipes into the screen's load.
  """
  @spec subscribe(Socket.t()) :: Socket.t()
  def subscribe(%Socket{assigns: %{current_scope: scope}} = socket) do
    :ok = Profiles.subscribe(scope)
    :ok = Paths.subscribe(scope)
    socket
  end
end
