defmodule UformWeb.UserLive.Settings do
  use UformWeb, :live_view

  on_mount {UformWeb.UserAuth, :require_sudo_mode}

  alias Uform.Accounts
  alias Uform.Accounts.User

  @guest_password_note "Add your email first to set a password."

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="narrow" active={:settings}>
      <.header>
        Settings
        <:subtitle :if={@guest}>
          You're trying the demo. Add your email to keep your path and progress.
        </:subtitle>
      </.header>

      <section id="email-settings" aria-labelledby="email-title">
        <h2 id="email-title" class="text-lg text-ink">Email</h2>
        <p class="mt-0.5 text-sm text-ink-muted">
          {if @guest,
            do: "uform sends a link to confirm it.",
            else: "uform sends a link to the new address to confirm the change."}
        </p>
        <.panel class="mt-3 p-4 sm:p-5">
          <.form
            for={@email_form}
            id="email_form"
            phx-submit="update_email"
            phx-change="validate_email"
            novalidate
          >
            <.input
              field={@email_form[:email]}
              type="email"
              aria-labelledby="email-title"
              autocomplete="username"
              spellcheck="false"
              required
              phx-debounce="blur"
            />
            <.button
              id="update-email"
              variant={if @guest, do: "primary", else: "secondary"}
              phx-disable-with="Sending…"
              class="max-sm:w-full"
            >
              {if @guest, do: "Add email", else: "Change email"}
            </.button>
          </.form>
        </.panel>
      </section>

      <section id="password-settings" aria-labelledby="password-title" class="mt-10">
        <h2 id="password-title" class="text-lg text-ink">Password</h2>
        <p :if={@guest} id="guest_password_note" class="mt-0.5 text-sm text-ink-muted">
          Add your email first to set a password.
        </p>
        <p :if={!@guest} class="mt-0.5 text-sm text-ink-muted">
          Saving a new password logs you out on your other devices.
        </p>
        <.panel :if={!@guest} class="mt-3 p-4 sm:p-5">
          <.form
            for={@password_form}
            id="password_form"
            action={~p"/users/update-password"}
            method="post"
            phx-change="validate_password"
            phx-submit="update_password"
            phx-trigger-action={@trigger_submit}
            novalidate
          >
            <.input
              field={@password_form[:password]}
              type="password"
              label="New password"
              hint="At least 12 characters."
              autocomplete="new-password"
              spellcheck="false"
              required
              phx-debounce="blur"
            />
            <.input
              field={@password_form[:password_confirmation]}
              type="password"
              label="Confirm new password"
              autocomplete="new-password"
              spellcheck="false"
              phx-debounce="blur"
            />
            <.button id="update-password" phx-disable-with="Saving…" class="max-sm:w-full">
              Save password
            </.button>
          </.form>
        </.panel>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    socket =
      case Accounts.update_user_email(socket.assigns.current_scope.user, token) do
        {:ok, _user} ->
          put_flash(socket, :info, "Email changed.")

        {:error, _} ->
          put_flash(
            socket,
            :error,
            "That link has expired or was already used. Change your email again for a new one."
          )
      end

    {:ok, push_navigate(socket, to: ~p"/users/settings")}
  end

  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    email_changeset = Accounts.change_user_email(user, %{}, validate_unique: false)
    password_changeset = Accounts.change_user_password(user, %{}, hash_password: false)

    socket =
      socket
      |> assign(:page_title, "Settings")
      |> assign(:guest, User.guest?(user))
      |> assign(:email_form, to_form(email_changeset))
      |> assign(:password_form, to_form(password_changeset))
      |> assign(:trigger_submit, false)

    {:ok, socket}
  end

  @impl true
  def handle_event("validate_email", params, socket) do
    %{"user" => user_params} = params

    email_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_email(user_params, validate_unique: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, email_form: email_form)}
  end

  def handle_event("update_email", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_or_guest?(user)

    case Accounts.change_user_email(user, user_params) do
      %{valid?: true} = changeset ->
        Accounts.deliver_user_update_email_instructions(
          Ecto.Changeset.apply_action!(changeset, :insert),
          user.email,
          &url(~p"/users/settings/confirm-email/#{&1}")
        )

        info = "Check your new address for the link that confirms the change."
        {:noreply, socket |> put_flash(:info, info)}

      changeset ->
        {:noreply, assign(socket, :email_form, to_form(changeset, action: :insert))}
    end
  end

  def handle_event("validate_password", params, socket) do
    %{"user" => user_params} = params

    password_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_password(user_params, hash_password: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, password_form: password_form)}
  end

  # Setting a password expires every session, and a guest has no email to
  # log back in with: they add an email first.
  def handle_event("update_password", _params, %{assigns: %{guest: true}} = socket) do
    {:noreply, put_flash(socket, :error, @guest_password_note)}
  end

  def handle_event("update_password", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)

    case Accounts.change_user_password(user, user_params) do
      %{valid?: true} = changeset ->
        {:noreply, assign(socket, trigger_submit: true, password_form: to_form(changeset))}

      changeset ->
        {:noreply, assign(socket, password_form: to_form(changeset, action: :insert))}
    end
  end
end
