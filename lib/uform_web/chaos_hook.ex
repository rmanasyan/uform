defmodule UformWeb.ChaosHook do
  @moduledoc """
  `on_mount` hook for the chaos panel. It assigns `@chaos` (nil unless
  `UFORM_CHAOS=1`, else `%{fault: atom}` for the signed-in user) and handles
  the panel's `"set_chaos"` event for every LiveView in the session.

  The fault arrives as a string from the browser and is matched against
  `Uform.LLM.Chaos.faults/0`, never turned into an atom. With chaos off the
  event is swallowed.
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4]

  alias Uform.LLM
  alias Uform.LLM.Chaos

  @doc "Assigns `:chaos` and attaches the `set_chaos` event hook."
  @spec on_mount(:default, map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    chaos =
      with true <- LLM.chaos_enabled?(), %{user: %{id: id}} <- socket.assigns[:current_scope] do
        %{fault: Chaos.fault(id)}
      else
        _ -> nil
      end

    {:cont,
     socket
     |> assign(:chaos, chaos)
     |> attach_hook(:chaos, :handle_event, &handle_event/3)}
  end

  defp handle_event("set_chaos", params, socket) do
    {:halt, set(params, socket)}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp set(
         %{"fault" => value},
         %{assigns: %{chaos: %{}, current_scope: %{user: %{id: id}}}} = socket
       )
       when is_binary(value) do
    case Enum.find(Chaos.faults(), &(Atom.to_string(&1) == value)) do
      nil ->
        socket

      fault ->
        Chaos.put_fault(id, fault)
        assign(socket, :chaos, %{fault: fault})
    end
  end

  defp set(_params, socket), do: socket
end
