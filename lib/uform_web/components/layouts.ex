defmodule UformWeb.Layouts do
  @moduledoc """
  The app shell: the top bar with the wordmark and account menu, the section
  tabs (a bottom tab bar on phones), and the flash toasts.
  """
  use UformWeb, :html

  alias Uform.Accounts.User

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  defp sections do
    [
      {:today, gettext("Today"), "hero-sun", ~p"/today"},
      {:path, gettext("Path"), "hero-map", ~p"/path"},
      {:gaps, gettext("Gaps"), "hero-puzzle-piece", ~p"/gaps"},
      {:progress, gettext("Progress"), "hero-chart-bar", ~p"/progress"},
      {:profile, gettext("Profile"), "hero-user-circle", ~p"/profile"}
    ]
  end

  @doc """
  Renders the app layout around a page.

  `active` marks the current section tab (`:today`, `:path`, `:gaps`,
  `:progress` or `:profile`). The tabs show only to a logged-in user.
  `width` is `"narrow"` for forms, `"default"` for most pages and
  `"wide"` for the path.

  ## Examples

      <Layouts.app flash={@flash} current_scope={@current_scope} active={:today}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :active, :atom, default: nil, doc: "the current section"
  attr :width, :string, default: "default", values: ~w(narrow default wide)

  slot :inner_block, required: true

  def app(assigns) do
    assigns =
      assign(assigns,
        sections: sections(),
        user: assigns.current_scope && assigns.current_scope.user
      )

    ~H"""
    <a
      href="#main"
      class="sr-only focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-[60] focus:rounded-control focus:bg-surface focus:px-4 focus:py-2 focus:shadow-float"
    >
      {gettext("Skip to content")}
    </a>
    <header class="sticky top-0 z-40 border-b border-line/70 bg-canvas/85 backdrop-blur-md">
      <div class="mx-auto flex h-16 max-w-6xl items-center gap-6 px-4 sm:px-6">
        <.link
          id="home-link"
          navigate={if @user, do: ~p"/today", else: ~p"/"}
          class="rounded-control"
        >
          <.wordmark />
        </.link>
        <nav :if={@user} aria-label={gettext("Sections")} class="hidden flex-1 md:block">
          <ul class="flex items-center gap-1">
            <li :for={{key, label, icon, href} <- @sections}>
              <.link
                navigate={href}
                aria-current={@active == key && "page"}
                class={[
                  "flex items-center gap-2 rounded-control px-3 py-2 text-sm font-medium",
                  "transition-colors duration-(--motion-fast)",
                  "text-ink-muted hover:bg-sunk hover:text-ink",
                  "aria-[current=page]:bg-surface aria-[current=page]:text-ink aria-[current=page]:shadow-raise"
                ]}
              >
                <.icon name={icon} class="size-4.5" />
                {label}
              </.link>
            </li>
          </ul>
        </nav>
        <div class="ml-auto flex items-center gap-2">
          <.theme_toggle class={@user && "hidden sm:flex"} />
          <.account_menu :if={@user} user={@user} />
          <div :if={!@user} class="flex items-center gap-1">
            <.button variant="ghost" size="sm" navigate={~p"/users/log-in"}>
              {gettext("Log in")}
            </.button>
            <.button size="sm" navigate={~p"/users/register"}>{gettext("Sign up")}</.button>
          </div>
        </div>
      </div>
    </header>

    <main
      id="main"
      class={[
        "mx-auto px-4 pt-6 pb-28 sm:px-6 sm:pt-10 md:pb-16",
        @width == "narrow" && "max-w-xl",
        @width == "default" && "max-w-3xl",
        @width == "wide" && "max-w-5xl"
      ]}
    >
      {render_slot(@inner_block)}
    </main>

    <nav
      :if={@user}
      aria-label={gettext("Sections")}
      class="fixed inset-x-0 bottom-0 z-40 border-t border-line bg-surface/95 pb-[env(safe-area-inset-bottom)] backdrop-blur-md md:hidden"
    >
      <ul class="mx-auto grid max-w-md grid-cols-5">
        <li :for={{key, label, icon, href} <- @sections}>
          <.link
            navigate={href}
            aria-current={@active == key && "page"}
            class={[
              "flex flex-col items-center gap-0.5 py-2 text-[0.6875rem] font-medium text-ink-faint",
              "aria-[current=page]:text-primary"
            ]}
          >
            <.icon name={icon} class="size-6" />
            {label}
          </.link>
        </li>
      </ul>
    </nav>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  The uform wordmark: one word in the display face at 500, its "u" (you) in
  the person's amber and "form" in ink (docs/design.md § Brand).

  Colour is the only thing that sets the "u" apart: no tile, no gap, no
  second weight. The word stays inline, with no whitespace between the two
  spans, so a link around it is named "uform" (a flex row would read
  "u form"). `class` adds to the outer span, say a size.
  """
  attr :class, :any, default: nil

  def wordmark(assigns) do
    ~H"""
    <span
      class={[
        "font-display text-xl leading-none font-medium tracking-[-0.02em] whitespace-nowrap text-ink select-none",
        @class
      ]}
      phx-no-format
    ><span class="text-primary">u</span>form</span>
    """
  end

  attr :user, :map, required: true

  defp account_menu(assigns) do
    assigns = assign(assigns, :guest?, User.guest?(assigns.user))

    ~H"""
    <div
      class="relative"
      id="account-menu"
      phx-click-away={hide_menu()}
      phx-window-keydown={escape_menu()}
      phx-key="escape"
    >
      <button
        id="account-menu-button"
        type="button"
        phx-click={toggle_menu()}
        aria-haspopup="true"
        aria-expanded="false"
        aria-controls="account-menu-panel"
        class="flex h-9 max-w-48 items-center gap-2 rounded-full border border-line bg-surface pr-3 pl-1 text-sm font-medium text-ink hover:border-line-strong"
      >
        <span class={[
          "flex size-7 items-center justify-center rounded-full",
          @guest? && "bg-sun text-sun-ink",
          !@guest? && "bg-primary-soft text-primary-soft-ink"
        ]}>
          <.icon name={if @guest?, do: "hero-sparkles-mini", else: "hero-user-mini"} class="size-4" />
        </span>
        <span class="truncate">
          {if @guest?, do: gettext("Guest (demo)"), else: @user.email}
        </span>
      </button>
      <div
        id="account-menu-panel"
        class="absolute right-0 mt-2 hidden w-72 rounded-card border border-line bg-surface p-2 shadow-float"
      >
        <div :if={@guest?} class="mb-2 rounded-control bg-sun-soft p-3 text-sm text-sun-soft-ink">
          <p class="font-semibold">{gettext("You're trying the demo")}</p>
          <p class="mt-1 text-pretty">
            {gettext(
              "Logging out ends the demo, and this guest account can't be opened again. Add an email in Settings to keep your progress."
            )}
          </p>
        </div>
        <div class="flex items-center justify-between px-3 py-2 sm:hidden">
          <span class="text-sm text-ink-muted">{gettext("Theme")}</span>
          <.theme_toggle />
        </div>
        <.link
          navigate={~p"/users/settings"}
          class="flex items-center gap-2 rounded-control px-3 py-2 text-sm text-ink hover:bg-sunk"
        >
          <.icon name="hero-cog-6-tooth" class="size-4.5 text-ink-muted" />
          {if @guest?, do: gettext("Settings and save progress"), else: gettext("Settings")}
        </.link>
        <.link
          id="log-out-link"
          href={~p"/users/log-out"}
          method="delete"
          class={[
            "flex items-center gap-2 rounded-control px-3 py-2 text-sm hover:bg-sunk",
            @guest? && "text-danger",
            !@guest? && "text-ink"
          ]}
        >
          <.icon name="hero-arrow-right-start-on-rectangle" class="size-4.5" />
          {if @guest?, do: gettext("Log out and end the demo"), else: gettext("Log out")}
        </.link>
      </div>
    </div>
    """
  end

  # Opening moves focus to the first item. The selector matches only once
  # aria-expanded has flipped to "true", so closing leaves focus alone.
  defp toggle_menu do
    JS.toggle(
      to: "#account-menu-panel",
      in:
        {"transition ease-out-soft duration-150", "opacity-0 -translate-y-1",
         "opacity-100 translate-y-0"},
      out: {"transition ease-in-soft duration-100", "opacity-100", "opacity-0"}
    )
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#account-menu-button")
    |> JS.focus_first(to: "#account-menu-button[aria-expanded=true] + #account-menu-panel")
  end

  defp hide_menu(js \\ %JS{}) do
    js
    |> JS.hide(to: "#account-menu-panel")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "#account-menu-button")
  end

  # Escape closes an open menu and returns focus to its button; when the
  # menu is closed, the selector matches nothing and focus stays put.
  defp escape_menu do
    JS.focus(to: "#account-menu-button[aria-expanded=true]")
    |> hide_menu()
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      aria-live="polite"
      class="pointer-events-none fixed inset-x-4 bottom-24 z-50 flex flex-col items-end gap-2 md:inset-x-auto md:top-20 md:right-6 md:bottom-auto"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("Can't reach uform")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Reconnecting…")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong on our side")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Reconnecting…")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Switches between the system, light and dark themes. The choice is kept in
  localStorage and applied before paint by the script in `root.html.heex`,
  which also sets `aria-pressed` on every `[data-phx-theme]` button (the
  theme isn't known on the server, so LiveView patches leave that attribute
  alone). Each button has a 44 px tall tap target.
  """
  attr :class, :any, default: nil

  def theme_toggle(assigns) do
    ~H"""
    <div
      class={["relative flex items-center rounded-full border border-line bg-sunk p-0.5", @class]}
      role="group"
      aria-label={gettext("Colour theme")}
    >
      <span
        class={[
          "absolute top-0.5 left-0.5 size-8 rounded-full bg-surface shadow-raise",
          "transition-[left] duration-(--motion-base) ease-out-soft",
          "[[data-theme=light]_&]:left-[2.125rem] [[data-theme=dark]_&]:left-[4.125rem]",
          "[[data-theme-source=system]_&]:!left-0.5"
        ]}
        aria-hidden="true"
      />
      <button
        :for={
          {theme, icon, label} <- [
            {"system", "hero-computer-desktop-micro", gettext("System theme")},
            {"light", "hero-sun-micro", gettext("Light theme")},
            {"dark", "hero-moon-micro", gettext("Dark theme")}
          ]
        }
        type="button"
        class="relative flex size-8 items-center justify-center rounded-full text-ink-muted after:absolute after:inset-x-0 after:-inset-y-1.5 hover:text-ink"
        phx-click={JS.dispatch("phx:set-theme")}
        phx-mounted={JS.ignore_attributes(["aria-pressed"])}
        data-phx-theme={theme}
        aria-label={label}
        title={label}
      >
        <.icon name={icon} class="size-4" />
      </button>
    </div>
    """
  end
end
