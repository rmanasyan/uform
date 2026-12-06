defmodule UformWeb.UserLive.Confirmation do
  use UformWeb, :live_view

  alias Uform.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="narrow">
      <.header>
        {@page_title}
        <:subtitle><span class="wrap-break-word">Welcome, {@user.email}.</span></:subtitle>
      </.header>

      <div class="max-w-sm">
        <.form
          :if={!@user.confirmed_at}
          for={@form}
          id="confirmation_form"
          phx-mounted={JS.focus_first()}
          phx-submit="submit"
          action={~p"/users/log-in?_action=confirmed"}
          phx-trigger-action={@trigger_submit}
        >
          <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
          <div class="flex flex-col gap-2">
            <.button
              id="confirm-remember"
              name={@form[:remember_me].name}
              value="true"
              phx-disable-with="Confirming…"
              variant="primary"
            >
              Confirm and stay logged in
            </.button>
            <.button id="confirm-once" phx-disable-with="Confirming…">
              Confirm and log in only this time
            </.button>
          </div>
        </.form>

        <.form
          :if={@user.confirmed_at}
          for={@form}
          id="login_form"
          phx-submit="submit"
          phx-mounted={JS.focus_first()}
          action={~p"/users/log-in"}
          phx-trigger-action={@trigger_submit}
        >
          <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
          <div class="flex flex-col gap-2">
            <%= if @current_scope do %>
              <.button id="log-in-token" phx-disable-with="Logging in…" variant="primary">
                Log in
              </.button>
            <% else %>
              <.button
                id="log-in-token-remember"
                name={@form[:remember_me].name}
                value="true"
                phx-disable-with="Logging in…"
                variant="primary"
              >
                Keep me logged in on this device
              </.button>
              <.button id="log-in-token-once" phx-disable-with="Logging in…">
                Log me in only this time
              </.button>
            <% end %>
          </div>
        </.form>

        <p :if={!@user.confirmed_at} id="password-tip" class="mt-6 text-sm text-ink-muted text-pretty">
          Prefer a password? You can set one in Settings once you're in.
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_magic_link_token(token) do
      form = to_form(%{"token" => token}, as: "user")

      title = if user.confirmed_at, do: "Log in", else: "Confirm your account"

      {:ok, assign(socket, page_title: title, user: user, form: form, trigger_submit: false),
       temporary_assigns: [form: nil]}
    else
      {:ok,
       socket
       |> put_flash(:error, "That link has expired or was already used. Ask for a new one below.")
       |> push_navigate(to: ~p"/users/log-in")}
    end
  end

  @impl true
  def handle_event("submit", %{"user" => params}, socket) do
    {:noreply, assign(socket, form: to_form(params, as: "user"), trigger_submit: true)}
  end
end
