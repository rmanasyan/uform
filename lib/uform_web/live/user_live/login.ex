defmodule UformWeb.UserLive.Login do
  use UformWeb, :live_view

  alias Uform.Accounts
  alias Uform.Accounts.User

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={floating_flash(@flash, @notice)}
      current_scope={@current_scope}
      width="narrow"
      active={:log_in}
    >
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
            phx-mounted={@focus == :email && JS.focus()}
          />
          <.button
            id="log-in-magic"
            variant="primary"
            class="max-sm:w-full"
            phx-mounted={@focus == :magic && JS.focus()}
          >
            Log in with email
          </.button>
        </.form>

        <.toast
          :if={match?({:link_sent, _}, @notice)}
          id="link-sent"
          kind={:success}
          title="Check your email"
          class="mt-4"
        >
          {elem(@notice, 1)} Open the link on this device to log in here.
        </.toast>

        <section id="password-login" class="mt-8 border-t border-line pt-4">
          <h2 id="password-login-title" class="text-base">
            <button
              id="password-login-toggle"
              type="button"
              aria-expanded={to_string(@password_open)}
              aria-controls="password-login-body"
              phx-click={toggle_password()}
              class={[
                "group -ml-1 inline-flex min-h-9 items-center gap-1 rounded-control px-1 text-ink max-sm:min-h-11",
                "transition-[color] duration-(--motion-fast) hover:text-primary"
              ]}
            >
              Use a password instead
              <.icon
                name="hero-chevron-right-mini"
                class="size-4 text-ink-muted transition-transform duration-(--motion-fast) ease-out-soft group-aria-expanded:rotate-90"
              />
            </button>
          </h2>

          <div id="password-login-body" class={["pt-2", !@password_open && "hidden"]}>
            <p class="text-sm text-ink-muted">If you've set one in Settings.</p>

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
                phx-hook=".MirrorEmail"
                data-source="login_form_magic_email"
              />
              <.input
                id="user_password"
                name="user[password]"
                value=""
                type="password"
                label="Password"
                errors={@password_errors}
                autocomplete="current-password"
                spellcheck="false"
                phx-mounted={@focus == :password && JS.focus()}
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
          </div>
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

      <script :type={Phoenix.LiveView.ColocatedHook} name=".MirrorEmail">
        // Mirrors the email typed for the link into the password form's own
        // email field, until that field is typed in itself. The password form
        // still posts its own field.
        export default {
          mounted() {
            this.source = document.getElementById(this.el.dataset.source)
            this.mirror = () => {
              if (!this.el.dataset.typed && !this.el.readOnly) this.el.value = this.source.value
            }
            this.typed = () => { this.el.dataset.typed = "true" }
            this.source?.addEventListener("input", this.mirror)
            this.el.addEventListener("input", this.typed)
          },
          destroyed() {
            this.source?.removeEventListener("input", this.mirror)
          }
        }
      </script>
    </Layouts.app>
    """
  end

  # The disclosure around the password form: shows or hides it and keeps
  # the button's aria-expanded in step.
  defp toggle_password do
    JS.toggle(to: "#password-login-body")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#password-login-toggle")
  end

  # A message about one of this page's forms comes with the `:email` flash
  # beside it, and shows inline by that form instead of as a floating
  # toast: with `:info`, a link was sent (Log in with email, or Sign up);
  # with `:error`, the email and password didn't match (the session
  # controller). The flash itself is left as it is, so the connected mount
  # reads it too.
  defp notice(flash) do
    email = Phoenix.Flash.get(flash, :email)
    error = Phoenix.Flash.get(flash, :error)
    info = Phoenix.Flash.get(flash, :info)

    cond do
      email && error -> {:password_error, error}
      email && info -> {:link_sent, info}
      true -> nil
    end
  end

  defp floating_flash(flash, {:password_error, _}), do: Map.delete(flash, "error")
  defp floating_flash(flash, {:link_sent, _}), do: Map.delete(flash, "info")
  defp floating_flash(flash, nil), do: flash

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
    user = socket.assigns.current_scope && socket.assigns.current_scope.user
    email = Phoenix.Flash.get(socket.assigns.flash, :email) || (user && user.email)
    notice = notice(socket.assigns.flash)
    # reauthenticating with a password already set: the password form leads
    password_route? =
      match?({:password_error, _}, notice) or (user != nil and user.hashed_password != nil)

    {:ok,
     assign(socket,
       page_title: "Log in",
       form: to_form(%{"email" => email}, as: "user"),
       trigger_submit: false,
       notice: notice,
       password_open: password_route?,
       password_errors: password_errors(notice),
       focus: focus(notice, user, password_route?)
     )}
  end

  defp password_errors({:password_error, message}), do: [message]
  defp password_errors(_notice), do: []

  # Where focus starts: the password after a failed password login or when
  # reauthenticating with one, the link button when reauthenticating
  # without one (the email is read-only), else the email field.
  defp focus({:password_error, _}, _user, _password_route?), do: :password
  defp focus(_notice, nil, _password_route?), do: :email
  defp focus(_notice, _user, true), do: :password
  defp focus(_notice, _user, _password_route?), do: :magic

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
     |> put_flash(:email, String.slice(email, 0, 160))
     |> push_navigate(to: ~p"/users/log-in")}
  end

  defp local_mail_adapter? do
    Application.get_env(:uform, Uform.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
