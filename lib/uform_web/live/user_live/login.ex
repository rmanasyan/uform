defmodule UformWeb.UserLive.Login do
  use UformWeb, :live_view

  alias Uform.Accounts
  alias Uform.Accounts.User

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="narrow" active={:log_in}>
      <.header>
        Log in
        <:subtitle>
          <%= if @current_scope do %>
            You need to reauthenticate to change your email or password.
          <% else %>
            No account yet? <.link
              id="to-register"
              navigate={~p"/users/register"}
              class="link inline-flex items-center font-medium max-sm:min-h-11"
              phx-no-format
            >Sign up</.link>
          <% end %>
        </:subtitle>
      </.header>

      <div class="max-w-sm">
        <.form
          :let={f}
          for={@form}
          id="login_form_magic"
          action={~p"/users/log-in"}
          phx-submit="submit_magic"
        >
          <.input
            readonly={!!@current_scope}
            field={f[:email]}
            type="email"
            label="Email"
            hint="uform emails you a link that logs you in."
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />
          <.button id="log-in-magic" variant="primary" class="max-sm:w-full">
            Log in with email
          </.button>
        </.form>

        <section
          id="password-login"
          aria-labelledby="password-login-title"
          class="mt-8 border-t border-line pt-8"
        >
          <h2 id="password-login-title" class="text-lg text-ink">Log in with a password</h2>
          <p class="mt-0.5 text-sm text-ink-muted">If you've set one in Settings.</p>

          <.form
            :let={f}
            for={@form}
            id="login_form_password"
            action={~p"/users/log-in"}
            phx-submit="submit_password"
            phx-trigger-action={@trigger_submit}
            class="mt-4"
          >
            <.input
              readonly={!!@current_scope}
              field={f[:email]}
              type="email"
              label="Email"
              autocomplete="username"
              spellcheck="false"
              required
            />
            <.input
              field={@form[:password]}
              type="password"
              label="Password"
              autocomplete="current-password"
              spellcheck="false"
            />
            <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
              <.button id="log-in-remember" name={@form[:remember_me].name} value="true">
                Log in and stay logged in
              </.button>
              <.button id="log-in-once" variant="ghost">
                Log in only this time
              </.button>
            </div>
          </.form>
        </section>

        <div
          :if={local_mail_adapter?()}
          id="local-mail-note"
          class="mt-8 flex gap-3 rounded-card bg-sunk p-4 text-sm text-ink-muted"
        >
          <.icon name="hero-information-circle" class="size-5 shrink-0 text-ink-faint" />
          <p>
            You are running the local mail adapter. To see sent emails, visit <.link
              href="/dev/mailbox"
              class="link"
            >the mailbox page</.link>.
          </p>
        </div>
      </div>
    </Layouts.app>
    """
  end

  # A guest has no email or password to log in again with: Settings is where
  # they add an email to keep their progress.
  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: %User{guest: true}}}} = socket) do
    {:ok,
     socket
     |> put_flash(
       :info,
       "You're using the demo as a guest. Add your email here to keep your progress."
     )
     |> redirect(to: ~p"/users/settings")}
  end

  def mount(_params, _session, socket) do
    email =
      Phoenix.Flash.get(socket.assigns.flash, :email) ||
        get_in(socket.assigns, [:current_scope, Access.key(:user), Access.key(:email)])

    form = to_form(%{"email" => email}, as: "user")

    {:ok, assign(socket, page_title: "Log in", form: form, trigger_submit: false)}
  end

  @impl true
  def handle_event("submit_password", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end

  def handle_event("submit_magic", %{"user" => %{"email" => email}}, socket) do
    if user = Accounts.get_user_by_email(email) do
      Accounts.deliver_login_instructions(
        user,
        &url(~p"/users/log-in/#{&1}")
      )
    end

    info =
      "If your email is in our system, you will receive instructions for logging in shortly."

    {:noreply,
     socket
     |> put_flash(:info, info)
     |> push_navigate(to: ~p"/users/log-in")}
  end

  defp local_mail_adapter? do
    Application.get_env(:uform, Uform.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
