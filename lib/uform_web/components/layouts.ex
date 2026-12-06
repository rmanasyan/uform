defmodule UformWeb.Layouts do
  @moduledoc """
  The app shell: the top bar with the wordmark, the section tabs and the
  account menu (the tabs move to a bottom tab bar under 60rem, `shell:`),
  a guest's log-out confirmation, and the flash toasts; and `split/1`, the
  main and side columns a screen lays out inside it. Light only.
  """
  use UformWeb, :html

  alias Uform.Accounts.User
  alias UformWeb.CoreComponents

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  # {key, label, {icon, the current tab's solid icon}, href}. The icon names
  # are written out in full so Tailwind's scanner generates both.
  defp sections do
    [
      {:today, gettext("Today"), {"hero-sun", "hero-sun-solid"}, ~p"/today"},
      {:path, gettext("Path"), {"hero-map", "hero-map-solid"}, ~p"/path"},
      {:gaps, gettext("Gaps"), {"hero-puzzle-piece", "hero-puzzle-piece-solid"}, ~p"/gaps"},
      {:progress, gettext("Progress"), {"hero-chart-bar", "hero-chart-bar-solid"}, ~p"/progress"},
      {:profile, gettext("Profile"), {"hero-user-circle", "hero-user-circle-solid"}, ~p"/profile"}
    ]
  end

  @doc """
  Renders the app layout around a page.

  `active` marks the current section tab (`:today`, `:path`, `:gaps`,
  `:progress` or `:profile`). The tabs show only to a logged-in user; a
  signed-out page passes `:log_in` or `:sign_up`, which marks the bar's
  own link to it with `aria-current="page"`, and Settings passes
  `:settings`, which marks the account menu's Settings row the same way.
  The top bar and the page share one `max-w-5xl` column on every page,
  signed in or out, so the wordmark, the tabs and the page title start on
  the same edge and never move between pages (docs/design.md, Page rules).
  `width` says how much of it the content takes, always from that edge:

    * `"narrow"`, a form: held to `max-w-xl`.
    * `"medium"`, a screen laid out for one reading column (the skill
      map): held to `max-w-3xl` at every width.
    * `"default"`, an app screen: held to `max-w-3xl` below `lg`, so a
      single column never stretches on a tablet or a half-width window,
      and the whole column from `lg`, where a screen that leads with one
      object puts what supports it beside it with `split/1`.
    * `"full"`, the landing page and the style guide: the whole column.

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
  attr :width, :string, default: "default", values: ~w(narrow medium default full)

  attr :chaos, :map,
    default: nil,
    doc: "the demo's chaos state (`%{fault: atom}`); a chip in the bar when set"

  slot :inner_block, required: true

  def app(assigns) do
    user = assigns.current_scope && assigns.current_scope.user

    assigns =
      assign(assigns,
        sections: sections(),
        user: user,
        guest?: user != nil and User.guest?(user),
        hold: hold(assigns.width)
      )

    ~H"""
    <a
      href="#main"
      class="sr-only focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-[60] focus:rounded-control focus:bg-surface focus:px-4 focus:py-2 focus:shadow-float"
    >
      {gettext("Skip to content")}
    </a>
    <header class="sticky top-0 z-40 border-b border-line bg-canvas">
      <div class="mx-auto flex h-14 max-w-5xl items-center gap-4 px-4 sm:px-6 shell:gap-8">
        <.link
          id="home-link"
          navigate={if @user, do: ~p"/today", else: ~p"/"}
          class="-mx-1.5 -my-1 rounded-control px-1.5 py-1 max-sm:-my-3 max-sm:py-3"
        >
          <.wordmark />
        </.link>
        <nav :if={@user} aria-label={gettext("Sections")} class="hidden h-full flex-1 shell:block">
          <ul class="flex h-full items-stretch gap-1">
            <li :for={{key, label, _icon, href} <- @sections}>
              <.link
                navigate={href}
                aria-current={@active == key && "page"}
                class={[
                  "relative flex h-full items-center px-3 text-sm font-medium",
                  "text-ink-muted transition-[color] duration-(--motion-fast) ease-out-soft",
                  "hover:text-ink active:text-ink focus-visible:-outline-offset-2",
                  "after:absolute after:inset-x-3 after:-bottom-px after:h-0.5 after:bg-transparent",
                  "after:transition-[background-color] after:duration-(--motion-fast)",
                  "not-aria-[current=page]:hover:after:bg-line-strong",
                  "aria-[current=page]:text-ink aria-[current=page]:after:bg-primary"
                ]}
              >
                {label}
              </.link>
            </li>
          </ul>
        </nav>
        <div class="ml-auto flex min-w-0 items-center gap-2">
          <.chaos_panel :if={@chaos} chaos={@chaos} />
          <.account_menu
            :if={@user}
            user={@user}
            guest?={@guest?}
            active={@active}
            compact?={@chaos != nil}
          />
          <div :if={!@user} class="flex items-center gap-1 sm:gap-2">
            <.button
              id="log-in-link"
              variant="ghost"
              size="sm"
              navigate={~p"/users/log-in"}
              aria-current={@active == :log_in && "page"}
              class="aria-[current=page]:text-ink"
            >
              {gettext("Log in")}
            </.button>
            <.button
              id="sign-up-link"
              size="sm"
              navigate={~p"/users/register"}
              aria-current={@active == :sign_up && "page"}
              class="aria-[current=page]:bg-sunk"
            >
              {gettext("Sign up")}
            </.button>
          </div>
        </div>
      </div>
    </header>

    <main
      id="main"
      class={[
        "mx-auto max-w-5xl px-4 pt-6 sm:px-6 sm:pt-10",
        if(@user, do: "pb-28 shell:pb-16", else: "pb-16")
      ]}
    >
      <div id="page" class={@hold}>{render_slot(@inner_block)}</div>
    </main>

    <nav
      :if={@user}
      aria-label={gettext("Sections")}
      class="fixed inset-x-0 bottom-0 z-40 border-t border-line bg-surface pb-[env(safe-area-inset-bottom)] shell:hidden"
    >
      <ul class="mx-auto grid max-w-md grid-cols-5">
        <li :for={{key, label, {icon, current_icon}, href} <- @sections}>
          <.link
            navigate={href}
            aria-current={@active == key && "page"}
            class={[
              "relative flex min-h-14 flex-col items-center justify-center gap-0.5 pt-1.5 pb-1 text-xs font-medium",
              "text-ink-muted transition-[color] duration-(--motion-fast) ease-out-soft",
              "active:text-ink focus-visible:-outline-offset-2",
              "before:absolute before:inset-x-4 before:-top-px before:h-0.5 before:bg-transparent",
              "aria-[current=page]:text-primary aria-[current=page]:before:bg-primary"
            ]}
          >
            <.icon name={if @active == key, do: current_icon, else: icon} class="size-6" />
            {label}
          </.link>
        </li>
      </ul>
    </nav>

    <.log_out_sheet :if={@guest?} />

    <.flash_group flash={@flash} />
    """
  end

  defp hold("narrow"), do: "max-w-xl"
  defp hold("medium"), do: "max-w-3xl"
  defp hold("default"), do: "max-lg:max-w-3xl"
  defp hold("full"), do: nil

  @doc """
  Splits a screen into a main column and a side column from `lg`: the
  main column takes what's left beside a 20rem side column, 3rem apart,
  both from the top. Below `lg` they stack, main first, as they read; the
  DOM keeps that order, so focus and screen readers follow what's seen.

  `main` holds the screen's leading object (Today's session, Path's
  steps); `aside` holds what supports it (the path's standing, the pace).
  Each stacks its sections 2.5rem apart, as a page does. The columns are
  `<id>-main` and `<id>-aside`.

  ## Examples

      <Layouts.split id="path-split">
        <:main><.steps ... /></:main>
        <:aside><.plan_fit ... /></:aside>
      </Layouts.split>
  """
  attr :id, :string, required: true, doc: "the split's id; its columns take `-main` and `-aside`"
  slot :main, required: true, doc: "the screen's leading object"
  slot :aside, required: true, doc: "what supports it, beside it from `lg`"

  def split(assigns) do
    ~H"""
    <div id={@id} class="grid gap-10 lg:grid-cols-[minmax(0,1fr)_20rem] lg:items-start lg:gap-x-12">
      <div id={"#{@id}-main"} class="min-w-0 space-y-10">{render_slot(@main)}</div>
      <div id={"#{@id}-aside"} class="min-w-0 space-y-10">{render_slot(@aside)}</div>
    </div>
    """
  end

  @doc """
  The uform wordmark: "uform." in the brand face (Newsreader) at 500, its
  "u" (you) in the person's amber, "form" and the full stop in ink, so the
  name reads as a sentence, "you form." (docs/design.md § Brand, D12).

  Colour is the only thing that sets the "u" apart: no tile, no gap, no
  second weight. The word stays inline, with no whitespace between the
  spans, so a link around it is named "uform"; the stop is hidden from
  screen readers, so it isn't read as "uform dot". `class` is the size: it
  defaults to `text-2xl` (the top bar, the old 23px grotesk's x-height) and
  a caller's size replaces it, as in `<.wordmark class="text-3xl" />`.
  """
  attr :class, :any, default: "text-2xl", doc: "the size utility; replaces text-2xl"

  def wordmark(assigns) do
    ~H"""
    <span
      class={[
        "font-brand leading-none font-medium tracking-wordmark whitespace-nowrap text-ink select-none",
        @class
      ]}
      phx-no-format
    ><span class="text-primary">u</span>form<span aria-hidden="true">.</span></span>
    """
  end

  attr :user, :map, required: true
  attr :guest?, :boolean, required: true
  attr :active, :atom, default: nil
  attr :compact?, :boolean, default: false

  # A disclosure, not an ARIA menu: a button that shows and hides a panel of
  # links. Escape closes it and returns focus to the button. A guest's log
  # out ends the demo for good, so it asks first, in the log-out sheet.
  #
  # `compact?` (the chaos chip is in the bar) folds the button to its avatar
  # and chevron beside the tabs (`shell:`), so the chip can name every fault
  # in full; the name stays as the button's text for screen readers, and the
  # button still ends on the column's edge.
  defp account_menu(assigns) do
    ~H"""
    <div
      class="relative min-w-0 shrink"
      id="account-menu"
      phx-click-away={hide_menu()}
      phx-window-keydown={escape_menu()}
      phx-key="escape"
    >
      <button
        id="account-menu-button"
        type="button"
        phx-click={toggle_menu()}
        aria-expanded="false"
        aria-controls="account-menu-panel"
        class={[
          "press group flex h-9 max-w-52 min-w-0 items-center gap-2 rounded-control border border-line-strong bg-surface pr-2 pl-1 max-sm:h-11 max-sm:pl-1.5",
          "text-sm font-medium text-ink transition-[background-color,transform] duration-(--motion-fast) ease-out-soft",
          "hover:bg-sunk aria-expanded:bg-sunk"
        ]}
      >
        <span class="flex size-7 shrink-0 items-center justify-center rounded-chip bg-sunk text-ink-muted">
          <.icon name="hero-user-mini" class="size-4" />
        </span>
        <span id="account-menu-label" class={["truncate", @compact? && "shell:sr-only"]}>
          {if @guest?, do: gettext("Guest (demo)"), else: @user.email}
        </span>
        <.icon
          name="hero-chevron-down-mini"
          class="size-4 shrink-0 text-ink-muted transition-transform duration-(--motion-fast) ease-out-soft group-aria-expanded:rotate-180"
        />
      </button>
      <div
        id="account-menu-panel"
        class="absolute right-0 mt-2 hidden w-72 rounded-card bg-surface p-1.5 shadow-float"
      >
        <div :if={@guest?} class="px-3 pt-2 pb-3 text-sm">
          <p class="font-medium text-ink">{gettext("You're trying the demo")}</p>
          <p class="mt-1 text-ink-muted text-pretty">
            {gettext("Add an email in Settings to keep your path and progress.")}
          </p>
        </div>
        <.link
          id="settings-link"
          navigate={~p"/users/settings"}
          aria-current={@active == :settings && "page"}
          class={[menu_row(), "aria-[current=page]:bg-sunk aria-[current=page]:font-medium"]}
        >
          <.icon name="hero-cog-6-tooth" class="size-4.5 text-ink-muted" />
          {if @guest?, do: gettext("Settings and save progress"), else: gettext("Settings")}
        </.link>
        <div class="mt-1.5 border-t border-line pt-1.5">
          <button
            :if={@guest?}
            id="end-demo"
            type="button"
            phx-click={confirm_end_demo()}
            class={menu_row(:danger)}
          >
            <.icon name="hero-arrow-right-start-on-rectangle" class="size-4.5" />
            {gettext("Log out and end the demo")}
          </button>
          <.link
            :if={!@guest?}
            id="log-out-link"
            href={~p"/users/log-out"}
            method="delete"
            class={menu_row()}
          >
            <.icon name="hero-arrow-right-start-on-rectangle" class="size-4.5 text-ink-muted" />
            {gettext("Log out")}
          </.link>
        </div>
      </div>
    </div>
    """
  end

  # A row of the account menu: 36 px, 44 px on phones. A row that ends
  # something (the guest's log out) is in danger.
  defp menu_row(tone \\ :ink) do
    [
      "press flex min-h-11 w-full items-center gap-2.5 rounded-control px-3 text-left text-sm sm:min-h-9",
      "transition-[background-color,transform] duration-(--motion-fast) ease-out-soft",
      "hover:bg-sunk active:bg-sunk focus-visible:-outline-offset-2",
      if(tone == :danger, do: "text-danger", else: "text-ink")
    ]
  end

  # The confirmation before a guest logs out. "Keep the demo" comes first,
  # so focus lands on the safe choice; #log-out-link is the link that
  # finally logs out.
  defp log_out_sheet(assigns) do
    ~H"""
    <.sheet id="log-out-sheet">
      <:title>{gettext("End the demo?")}</:title>
      <p class="max-w-prose text-sm text-ink-muted text-pretty">
        {gettext(
          "This guest can't be reopened, so logging out ends the demo for good. To keep your path, add an email in Settings first."
        )}
      </p>
      <:actions>
        <.button id="keep-demo" phx-click={JS.exec("data-cancel", to: "#log-out-sheet")}>
          {gettext("Keep the demo")}
        </.button>
        <.button id="log-out-link" variant="danger" href={~p"/users/log-out"} method="delete">
          {gettext("End the demo")}
        </.button>
      </:actions>
    </.sheet>
    """
  end

  # Opening moves focus to the first item. The selector matches only once
  # aria-expanded has flipped to "true", so closing leaves focus alone.
  defp toggle_menu do
    JS.toggle(
      to: "#account-menu-panel",
      time: CoreComponents.motion_ms(:fast),
      in:
        {"transition-[opacity,transform] ease-out-soft duration-(--motion-fast)",
         "opacity-0 -translate-y-1", "opacity-100 translate-y-0"},
      out:
        {"transition-opacity ease-in-soft duration-(--motion-fast)", "opacity-100", "opacity-0"}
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

  # The guest's log-out row: close the menu and ask first. Focus parks on the
  # account button before the menu hides (hiding the focused row would drop
  # focus, and LiveView's focus retry with it); show_sheet/2 remembers it and
  # moves focus into the sheet, and closing the sheet returns it there.
  defp confirm_end_demo do
    JS.focus(to: "#account-menu-button")
    |> hide_menu()
    |> show_sheet("log-out-sheet")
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
      class="pointer-events-none fixed inset-x-4 bottom-[calc(4.5rem+env(safe-area-inset-bottom))] z-50 flex flex-col items-end gap-2 shell:inset-x-auto shell:top-18 shell:right-6 shell:bottom-auto"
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
end
