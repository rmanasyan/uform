defmodule UformWeb.UserLive.Registration do
  use UformWeb, :live_view

  alias Uform.Accounts
  alias Uform.Accounts.User

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} width="narrow" active={:sign_up}>
      <.header>
        Sign up
        <:subtitle>
          Have an account? <.text_link id="to-log-in" navigate={~p"/users/log-in"}>Log in</.text_link>
        </:subtitle>
      </.header>

      <div class="max-w-sm">
        <.form
          for={@form}
          id="registration_form"
          phx-submit="save"
          phx-change="validate"
          novalidate
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            hint="uform sends a link to this address to confirm it."
            autocomplete="username"
            spellcheck="false"
            required
            phx-debounce="blur"
            phx-mounted={JS.focus()}
          />

          <.button
            id="sign-up-submit"
            phx-disable-with="Signing up…"
            variant="primary"
            class="max-sm:w-full"
          >
            Sign up
          </.button>
        </.form>

        <section id="sign-up-demo" class="mt-6 border-t border-line pt-6">
          <p class="text-sm text-ink-muted text-pretty">
            Just looking? Try uform on a sample learner's plan. No email needed.
          </p>
          <.demo_form id="sign-up-demo-form" button_id="sign-up-try-demo" class="mt-3" />
        </section>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: UformWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_email(%User{}, %{}, validate_unique: false)

    {:ok, socket |> assign(page_title: "Sign up") |> assign_form(changeset),
     temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        {:ok, _} =
          Accounts.deliver_login_instructions(
            user,
            &url(~p"/users/log-in/#{&1}")
          )

        {:noreply,
         socket
         |> put_flash(:info, "uform sent a link to #{user.email}.")
         |> put_flash(:email, user.email)
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_email(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
