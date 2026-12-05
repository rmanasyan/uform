defmodule UformWeb.CoreComponents do
  @moduledoc """
  The basic building blocks every page uses: flash toasts, buttons, form
  inputs, page headers, tables, data lists and icons, styled with uform's
  own Tailwind tokens (see `assets/css/app.css` and `docs/design.md`).

  Domain components (level picker, step card, estimate bar, budget meter,
  timeline, sheet and others) live in `UformWeb.UformComponents`. Both
  modules are imported into every LiveView and HTML module.
  """
  use Phoenix.Component
  use Gettext, backend: UformWeb.Gettext

  alias Phoenix.HTML.Form
  alias Phoenix.LiveView.JS

  @doc """
  Renders a flash notice as a toast in the top-right corner (bottom on
  small screens, above the tab bar). Clicking it dismisses it.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash id="saved" kind={:info} title="Saved">Your profile is up to date.</.flash>
  """
  attr :id, :string, doc: "the optional id of flash container"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :error], doc: "used for styling and flash lookup"
  attr :rest, :global, doc: "the arbitrary HTML attributes to add to the flash container"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> hide("##{@id}")}
      role={if @kind == :error, do: "alert", else: "status"}
      class="pointer-events-auto w-full sm:w-96"
      {@rest}
    >
      <div class={[
        "flex items-start gap-3 rounded-card border px-4 py-3 shadow-float",
        "motion-safe:animate-rise cursor-pointer",
        @kind == :info && "border-line bg-surface text-ink",
        @kind == :error && "border-danger/40 bg-danger-soft text-danger-soft-ink"
      ]}>
        <.icon
          :if={@kind == :info}
          name="hero-check-circle-mini"
          class="mt-0.5 size-5 shrink-0 text-primary"
        />
        <.icon
          :if={@kind == :error}
          name="hero-exclamation-circle-mini"
          class="mt-0.5 size-5 shrink-0"
        />
        <div class="min-w-0 flex-1 text-sm">
          <p :if={@title} class="font-semibold">{@title}</p>
          <p class="text-pretty">{msg}</p>
        </div>
        <button
          type="button"
          class="-m-1 rounded-control p-1 text-ink-faint transition-colors hover:text-ink"
          aria-label={gettext("Dismiss")}
        >
          <.icon name="hero-x-mark-mini" class="size-4" />
        </button>
      </div>
    </div>
    """
  end

  @doc """
  Renders a button, or a link styled as one when given `href`, `navigate`
  or `patch`.

  Variants: `primary` (the one main action), `secondary` (default),
  `ghost` (quiet, for toolbars) and `danger` (destructive). Extra `class`
  values are appended, so `class="w-full"` widens any variant.

  ## Examples

      <.button variant="primary" phx-click="done">Done</.button>
      <.button navigate={~p"/path"}>See the whole path</.button>
      <.button variant="ghost" size="sm" phx-click="skip">Skip</.button>
  """
  attr :rest, :global,
    include: ~w(href navigate patch method download name value disabled form type)

  attr :class, :any, default: nil
  attr :variant, :string, default: "secondary", values: ~w(primary secondary ghost danger)
  attr :size, :string, default: "md", values: ~w(sm md lg)
  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    assigns =
      assign(assigns, :classes, button_classes(assigns.variant, assigns.size, assigns.class))

    if rest[:href] || rest[:navigate] || rest[:patch] do
      ~H"""
      <.link class={@classes} {@rest}>
        {render_slot(@inner_block)}
      </.link>
      """
    else
      ~H"""
      <button class={@classes} {@rest}>
        {render_slot(@inner_block)}
      </button>
      """
    end
  end

  @doc false
  def button_classes(variant, size, extra) do
    [
      "inline-flex items-center justify-center gap-2 rounded-control font-semibold",
      "select-none whitespace-nowrap transition-[background-color,color,border-color,transform]",
      "duration-(--motion-fast) ease-out-soft active:scale-[0.98]",
      "disabled:pointer-events-none disabled:opacity-50",
      "phx-submit-loading:opacity-70 phx-click-loading:opacity-70",
      size_class(size),
      variant_class(variant),
      extra
    ]
  end

  # Small buttons grow to a 44 px tap target on phones.
  defp size_class("sm"), do: "h-8 px-3 text-sm max-sm:h-11"
  defp size_class("md"), do: "h-11 px-4 text-sm"
  defp size_class("lg"), do: "h-13 px-6 text-base"

  defp variant_class("primary"), do: "bg-primary text-primary-ink hover:bg-primary-hover"

  defp variant_class("secondary"),
    do: "border border-line-strong/60 bg-surface text-ink hover:border-line-strong hover:bg-sunk"

  defp variant_class("ghost"), do: "text-ink-muted hover:bg-sunk hover:text-ink"
  defp variant_class("danger"), do: "bg-danger text-danger-ink hover:bg-danger-hover"

  @doc """
  Renders an input with label and error messages.

  A `Phoenix.HTML.FormField` may be passed as argument,
  which is used to retrieve the input name, id, and values.
  Otherwise all attributes may be passed explicitly.

  ## Types

  This function accepts all HTML input types, considering that:

    * You may also set `type="select"` to render a `<select>` tag

    * `type="checkbox"` is used exclusively to render boolean values

    * For live file uploads, see `Phoenix.Component.live_file_input/1`

  See https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input
  for more information. Unsupported types, such as radio, are best
  written directly in your templates (or use `UformWeb.UformComponents`,
  for example `level_picker/1` and `day_picker/1`).

  ## Examples

  ```heex
  <.input field={@form[:email]} type="email" label="Email" />
  <.input name="my-input" errors={["oh no!"]} />
  ```

  ## Select type

  When using `type="select"`, you must pass the `options` and optionally
  a `value` to mark which option should be preselected.

  ```heex
  <.input field={@form[:user_type]} type="select" options={["Admin": "admin", "User": "user"]} />
  ```

  For more information on what kind of data can be passed to `options` see
  [`options_for_select`](https://phoenix-html.hexdocs.pm/Phoenix.HTML.Form.html#options_for_select/2).
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :hint, :string, default: nil, doc: "help text under the label"
  attr :value, :any

  attr :type, :string,
    default: "text",
    values: ~w(checkbox color date datetime-local email file month number password
               search select tel text textarea time url week hidden)

  attr :field, Phoenix.HTML.FormField,
    doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "the checked flag for checkbox inputs"
  attr :prompt, :string, default: nil, doc: "the prompt for select inputs"
  attr :options, :list, doc: "the options to pass to Phoenix.HTML.Form.options_for_select/2"
  attr :multiple, :boolean, default: false, doc: "the multiple flag for select inputs"
  attr :class, :any, default: nil, doc: "the input class to use over defaults"
  attr :error_class, :any, default: nil, doc: "the input error class to use over defaults"

  attr :rest, :global,
    include: ~w(accept autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size step inputmode)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(field: nil, id: assigns.id || field.id)
    |> assign(:errors, Enum.map(errors, &translate_error(&1)))
    |> assign_new(:name, fn -> if assigns.multiple, do: field.name <> "[]", else: field.name end)
    |> assign_new(:value, fn -> field.value end)
    |> input()
  end

  def input(%{type: "hidden"} = assigns) do
    ~H"""
    <input type="hidden" id={@id} name={@name} value={@value} {@rest} />
    """
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div class="mb-4">
      <label for={@id} class="inline-flex cursor-pointer items-center gap-3 text-sm text-ink">
        <input
          type="hidden"
          name={@name}
          value="false"
          disabled={@rest[:disabled]}
          form={@rest[:form]}
        />
        <input
          type="checkbox"
          id={@id}
          name={@name}
          value="true"
          checked={@checked}
          class={
            @class ||
              "size-5 cursor-pointer rounded-[0.375rem] border border-line-strong bg-surface accent-(--color-primary)"
          }
          {@rest}
        />
        <span>{@label}</span>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <.label_text :if={@label} label={@label} hint={@hint} />
        <select
          id={@id}
          name={@name}
          class={[
            @class || [control_class(), "pr-8"],
            @errors != [] && (@error_class || control_error_class())
          ]}
          multiple={@multiple}
          {@rest}
        >
          <option :if={@prompt} value="">{@prompt}</option>
          {Form.options_for_select(@options, @value)}
        </select>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <.label_text :if={@label} label={@label} hint={@hint} />
        <textarea
          id={@id}
          name={@name}
          class={[
            @class || [control_class(), "h-auto min-h-28 py-3"],
            @errors != [] && (@error_class || control_error_class())
          ]}
          {@rest}
        >{Form.normalize_value("textarea", @value)}</textarea>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # All other inputs text, datetime-local, url, password, etc. are handled here...
  def input(assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <.label_text :if={@label} label={@label} hint={@hint} />
        <input
          type={@type}
          name={@name}
          id={@id}
          value={Form.normalize_value(@type, @value)}
          class={[
            @class || control_class(),
            @errors != [] && (@error_class || control_error_class())
          ]}
          {@rest}
        />
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  @doc false
  def control_class do
    [
      "block h-11 w-full rounded-control border border-line-strong/70 bg-surface px-3.5",
      "text-base text-ink sm:text-sm",
      "transition-[border-color,box-shadow] duration-(--motion-fast)",
      "hover:border-line-strong focus:border-primary focus:outline-none",
      "focus:ring-3 focus:ring-primary/20",
      "disabled:cursor-not-allowed disabled:bg-sunk disabled:text-ink-muted",
      "[&[readonly]]:bg-sunk [&[readonly]]:text-ink-muted"
    ]
  end

  defp control_error_class, do: "border-danger focus:border-danger focus:ring-danger/20"

  attr :label, :string, required: true
  attr :hint, :string, default: nil

  defp label_text(assigns) do
    ~H"""
    <span class="mb-1.5 block text-sm font-medium text-ink">{@label}</span>
    <span :if={@hint} class="-mt-1 mb-1.5 block text-xs text-ink-muted">{@hint}</span>
    """
  end

  @doc """
  Renders a field error message. Used by inputs and by custom controls in
  `UformWeb.UformComponents`.
  """
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class="mt-1.5 flex items-center gap-1.5 text-sm text-danger">
      <.icon name="hero-exclamation-circle-mini" class="size-4 shrink-0" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  Renders a page header: the page title, an optional line under it, and
  actions aligned to the right.
  """
  attr :class, :any, default: nil
  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[
      "mb-6 flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between",
      @class
    ]}>
      <div class="min-w-0">
        <h1 class="font-display text-2xl font-bold tracking-tight text-ink text-balance sm:text-3xl">
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="mt-1.5 max-w-prose text-base text-ink-muted text-pretty">
          {render_slot(@subtitle)}
        </p>
      </div>
      <div :if={@actions != []} class="flex shrink-0 flex-wrap items-center gap-2">
        {render_slot(@actions)}
      </div>
    </header>
    """
  end

  @doc """
  Renders a table with generic styling.

  ## Examples

      <.table id="users" rows={@users}>
        <:col :let={user} label="id">{user.id}</:col>
        <:col :let={user} label="username">{user.username}</:col>
      </.table>
  """
  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :row_id, :any, default: nil, doc: "the function for generating the row id"
  attr :row_click, :any, default: nil, doc: "the function for handling phx-click on each row"

  attr :row_item, :any,
    default: &Function.identity/1,
    doc: "the function for mapping each row before calling the :col and :action slots"

  slot :col, required: true do
    attr :label, :string
  end

  slot :action, doc: "the slot for showing user actions in the last table column"

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-x-auto rounded-card border border-line bg-surface">
      <table class="w-full text-left text-sm">
        <thead class="border-b border-line text-ink-muted">
          <tr>
            <th :for={col <- @col} class="px-4 py-3 font-medium">{col[:label]}</th>
            <th :if={@action != []} class="px-4 py-3">
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>
        <tbody
          id={@id}
          phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}
          class="divide-y divide-line"
        >
          <tr :for={row <- @rows} id={@row_id && @row_id.(row)} class="hover:bg-sunk/60">
            <td
              :for={col <- @col}
              phx-click={@row_click && @row_click.(row)}
              class={["px-4 py-3 text-ink", @row_click && "hover:cursor-pointer"]}
            >
              {render_slot(col, @row_item.(row))}
            </td>
            <td :if={@action != []} class="w-0 px-4 py-3 font-semibold">
              <div class="flex gap-4">
                <%= for action <- @action do %>
                  {render_slot(action, @row_item.(row))}
                <% end %>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc """
  Renders a data list: a title and a value per row.

  ## Examples

      <.list>
        <:item title="Title">{@post.title}</:item>
        <:item title="Views">{@post.views}</:item>
      </.list>
  """
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <dl class="divide-y divide-line">
      <div :for={item <- @item} class="flex flex-col gap-1 py-3 sm:flex-row sm:gap-6">
        <dt class="w-40 shrink-0 text-sm text-ink-muted">{item.title}</dt>
        <dd class="text-sm text-ink">{render_slot(item)}</dd>
      </div>
    </dl>
    """
  end

  @doc """
  Renders a [Heroicon](https://heroicons.com).

  Heroicons come in three styles – outline, solid, and mini.
  By default, the outline style is used, but solid and mini may
  be applied by using the `-solid` and `-mini` suffix.

  You can customize the size and colors of the icons by setting
  width, height, and background color classes.

  Icons are extracted from the `deps/heroicons` directory and bundled within
  your compiled app.css by the plugin in `assets/vendor/heroicons.js`.

  ## Examples

      <.icon name="hero-x-mark" />
      <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
  """
  attr :name, :string, required: true
  attr :class, :any, default: "size-4"

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} aria-hidden="true" />
    """
  end

  ## JS Commands

  @doc """
  Shows the element(s) matching `selector` with a short fade and rise.
  Chains onto `js`.
  """
  @spec show(JS.t(), String.t()) :: JS.t()
  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-out-soft duration-200", "opacity-0 translate-y-2",
         "opacity-100 translate-y-0"}
    )
  end

  @doc """
  Hides the element(s) matching `selector` with a short fade and drop.
  Chains onto `js`.
  """
  @spec hide(JS.t(), String.t()) :: JS.t()
  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 150,
      transition:
        {"transition-all ease-in-soft duration-150", "opacity-100 translate-y-0",
         "opacity-0 translate-y-2"}
    )
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # However the error messages in our forms and APIs are generated
    # dynamically, so we need to translate them by calling Gettext
    # with our gettext backend as first argument. Translations are
    # available in the errors.po file (as we use the "errors" domain).
    if count = opts[:count] do
      Gettext.dngettext(UformWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(UformWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
