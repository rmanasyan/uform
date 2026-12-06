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
  small screens, above the tab bar). Clicking it dismisses it. Info is a
  surface with an ok mark (something was done); error is the danger tint.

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
        "flex cursor-pointer items-start gap-3 rounded-card border py-2 pr-2 pl-4 shadow-float",
        "motion-safe:animate-rise",
        @kind == :info && "border-line bg-surface text-ink",
        @kind == :error && "border-danger-soft bg-danger-soft text-danger-soft-ink"
      ]}>
        <.icon
          :if={@kind == :info}
          name="hero-check-circle-mini"
          class="mt-2.5 size-5 shrink-0 text-ok"
        />
        <.icon
          :if={@kind == :error}
          name="hero-exclamation-circle-mini"
          class="mt-2.5 size-5 shrink-0"
        />
        <div class="min-w-0 flex-1 py-2 text-sm">
          <p :if={@title} class="font-medium">{@title}</p>
          <p class="text-pretty wrap-break-word">{msg}</p>
        </div>
        <button
          type="button"
          class={[
            "press flex size-9 shrink-0 items-center justify-center rounded-control max-sm:size-11",
            "text-current/70 transition-[background-color,color,transform] duration-(--motion-fast)",
            "hover:bg-ink/5 hover:text-current active:bg-ink/10"
          ]}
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
  `ghost` (quiet, for toolbars) and `danger` (destructive). Sizes: `sm`
  (32 px), `md` (40 px) and `lg` (48 px, the landing page's); `sm` and `md`
  grow to a 44 px target on phones. Every variant shows hover, a pressed
  pixel, the global focus ring, disabled (the native attribute, 55% and
  `not-allowed`) and loading (dimmed with a progress cursor while LiveView
  waits on its `phx-click` or form submit). Extra `class` values are
  appended, so `class="w-full"` widens any variant.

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
        <.spinner />
        {render_slot(@inner_block)}
      </.link>
      """
    else
      ~H"""
      <button class={@classes} {@rest}>
        <.spinner />
        {render_slot(@inner_block)}
      </button>
      """
    end
  end

  @doc """
  The turning arrow a control shows while it waits on the server, hidden
  otherwise. By default it shows while LiveView marks its control loading:
  a clicked control (`phx-click-loading`), or the button that submits a
  form (`phx-submit-loading` on a submit button, whether its type is
  written or not). `class` gives its size and loading variants in place of
  the default ones. It spins only without reduced motion.
  """
  attr :class, :any, default: nil, doc: "replaces the default size and loading variants"

  def spinner(assigns) do
    ~H"""
    <.icon
      name="hero-arrow-path-mini"
      class={["hidden shrink-0 motion-safe:animate-spin", @class || spinner_class()]}
    />
    """
  end

  @doc """
  A text link: amber, underlined in the strong line, the line turning amber
  under the pointer (`.link` in `app.css`), with a 44 px target on phones.
  It takes `navigate`, `patch` or `href` like `<.link>`; `class` is
  appended (a size, a margin).

      <.text_link navigate={~p"/path"} id="see-path" class="text-sm">See the whole path</.text_link>
  """
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(href navigate patch method)
  slot :inner_block, required: true

  def text_link(assigns) do
    ~H"""
    <.link class={["link inline-flex items-center font-medium max-sm:min-h-11", @class]} {@rest}>
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc false
  def button_classes(variant, size, extra) do
    [
      "press inline-flex items-center justify-center gap-2 rounded-control border font-medium",
      "select-none whitespace-nowrap",
      "transition-[background-color,border-color,color,opacity,transform]",
      "duration-(--motion-fast) ease-out-soft",
      "disabled:cursor-not-allowed disabled:opacity-55",
      "phx-click-loading:cursor-progress phx-submit-loading:cursor-progress phx-submit-loading:opacity-100",
      size_class(size),
      variant_class(variant),
      extra
    ]
  end

  # Loading reads as loading, not as disabled: the control keeps its full
  # colour, takes a progress cursor and shows a turning arrow before its
  # label (a clicked control, or the button that submits a form while it
  # posts: LiveView marks only the submitter and the form, so the form's
  # other buttons stay still; a button with no type is a submit button).
  # app.js mirrors the loading classes onto aria-busy.
  defp spinner_class do
    [
      "size-4 phx-click-loading:inline-block",
      "[button.phx-submit-loading:not([type=button])_&]:inline-block"
    ]
  end

  # App controls are 32 and 40 px; on phones both grow to a 44 px target.
  defp size_class("sm"), do: "h-8 px-3 text-sm max-sm:h-11 max-sm:px-4"
  defp size_class("md"), do: "h-10 px-4 text-sm max-sm:h-11"
  defp size_class("lg"), do: "h-12 px-6 text-base"

  # Every variant keeps a 1px border, so all four are the same size.
  defp variant_class("primary"),
    do:
      "border-primary bg-primary text-primary-ink not-disabled:hover:border-primary-hover not-disabled:hover:bg-primary-hover"

  defp variant_class("secondary"),
    do: "border-line-strong bg-surface text-ink not-disabled:hover:bg-sunk"

  defp variant_class("ghost"),
    do: "border-transparent text-ink-muted not-disabled:hover:bg-sunk not-disabled:hover:text-ink"

  defp variant_class("danger"),
    do:
      "border-danger bg-danger text-danger-ink not-disabled:hover:border-danger-hover not-disabled:hover:bg-danger-hover"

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

  attr :inline_errors, :boolean,
    default: true,
    doc:
      "false leaves the messages to the caller, which renders them with the ids " <>
        "the field points at (`error_id/2`), say under a whole row"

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
      assigns
      |> assign_new(:checked, fn -> Form.normalize_value("checkbox", assigns[:value]) end)
      |> assign_error_ids()

    ~H"""
    <div class="mb-4">
      <label
        for={@id}
        class="inline-flex min-h-11 cursor-pointer items-center gap-3 text-sm text-ink has-disabled:cursor-not-allowed has-disabled:opacity-55 sm:min-h-9"
      >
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
          aria-invalid={@errors != [] && "true"}
          aria-describedby={@describedby}
          class={
            @class ||
              [
                "size-5 shrink-0 cursor-pointer accent-(--color-primary)",
                "enabled:hover:accent-(--color-primary-hover) disabled:cursor-not-allowed"
              ]
          }
          {@rest}
        />
        <span>{@label}</span>
      </label>
      <.error :for={{msg, error_id} <- @indexed_errors} :if={@inline_errors} id={error_id}>
        {msg}
      </.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    assigns = assign_error_ids(assigns)

    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <.label_text :if={@label} label={@label} hint={@hint} />
        <%!-- A single select drops the browser's arrow for the header chips'
             chevron (hero-chevron-down-mini in ink-muted), inset as far as
             the text, so it never crowds the edge. A multiple select is a
             list box and keeps its own look. --%>
        <span class="relative block">
          <select
            id={@id}
            name={@name}
            class={[
              @class || control_class(),
              !@multiple && "peer appearance-none pr-9",
              @errors != [] && (@error_class || control_error_class())
            ]}
            aria-invalid={@errors != [] && "true"}
            aria-describedby={@describedby}
            multiple={@multiple}
            {@rest}
          >
            <option :if={@prompt} value="">{@prompt}</option>
            {Form.options_for_select(@options, @value)}
          </select>
          <.icon
            :if={!@multiple}
            name="hero-chevron-down-mini"
            class="pointer-events-none absolute inset-y-0 right-3 my-auto size-4 text-ink-muted peer-disabled:opacity-55"
          />
        </span>
      </label>
      <.error :for={{msg, error_id} <- @indexed_errors} :if={@inline_errors} id={error_id}>
        {msg}
      </.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    assigns = assign_error_ids(assigns)

    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <.label_text :if={@label} label={@label} hint={@hint} />
        <textarea
          id={@id}
          name={@name}
          class={[
            @class || [control_class("min-h-28 py-2.5"), "h-auto"],
            @errors != [] && (@error_class || control_error_class())
          ]}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={@describedby}
          {@rest}
        >{Form.normalize_value("textarea", @value)}</textarea>
      </label>
      <.error :for={{msg, error_id} <- @indexed_errors} :if={@inline_errors} id={error_id}>
        {msg}
      </.error>
    </div>
    """
  end

  # All other inputs text, datetime-local, url, password, etc. are handled here...
  def input(assigns) do
    assigns = assign_error_ids(assigns)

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
          aria-invalid={@errors != [] && "true"}
          aria-describedby={@describedby}
          {@rest}
        />
      </label>
      <.error :for={{msg, error_id} <- @indexed_errors} :if={@inline_errors} id={error_id}>
        {msg}
      </.error>
    </div>
    """
  end

  # Each error gets an id the field points at (aria-describedby), so a screen
  # reader reads what to fix with the field. Without an `id` there is nothing
  # to point from, and the errors render without ids.
  defp assign_error_ids(%{errors: errors, id: id} = assigns) do
    ids = for {_msg, i} <- Enum.with_index(errors), do: id && error_id(id, i)

    assign(assigns,
      indexed_errors: Enum.zip(errors, ids),
      describedby: id && errors != [] && Enum.join(ids, " ")
    )
  end

  # A field is a well (bg-sunk) inside a 1px line-strong edge (3:1). The edge
  # never changes width: hover darkens it, focus draws the global ring inset
  # over it and lifts the well to the surface. An error turns the edge and
  # the ring danger; it keys off aria-invalid, a variant, so it outranks the
  # base edge and its hover in the cascade.
  # 40 px beside a 40 px button; 44 px and 16 px text on phones. `height`
  # replaces those heights (a textarea grows with its text).
  @doc false
  def control_class(height \\ "h-10 max-sm:h-11") do
    [
      "block w-full rounded-control border border-line-strong bg-sunk px-3",
      height,
      "text-base text-ink placeholder:text-ink-faint sm:text-sm",
      "transition-[border-color,background-color] duration-(--motion-fast) ease-out-soft",
      "hover:border-ink-faint focus:bg-surface focus-visible:-outline-offset-1",
      "aria-invalid:border-danger aria-invalid:hover:border-danger aria-invalid:focus-visible:outline-danger",
      "disabled:cursor-not-allowed disabled:opacity-55 disabled:hover:border-line-strong",
      "[&[readonly]]:bg-canvas [&[readonly]]:text-ink-muted"
    ]
  end

  # For a caller's own `class`, which drops control_class/0: the error edge.
  defp control_error_class,
    do: "border-danger hover:border-danger focus-visible:outline-danger"

  attr :label, :string, required: true
  attr :hint, :string, default: nil

  defp label_text(assigns) do
    ~H"""
    <span class="mb-1.5 block text-sm font-medium text-ink">{@label}</span>
    <span :if={@hint} class="-mt-1 mb-1.5 block text-xs text-ink-muted">{@hint}</span>
    """
  end

  @doc """
  The id of a field's `n`th error message (from 0), which the field points
  at with `aria-describedby`: `"years-elixir-error-0"`. Inputs, the custom
  controls and a caller that renders a field's errors itself all use it.
  """
  @spec error_id(String.t(), non_neg_integer()) :: String.t()
  def error_id(id, n) when is_binary(id) and is_integer(n), do: "#{id}-error-#{n}"

  @doc """
  Renders a field error message. Used by inputs and by custom controls in
  `UformWeb.UformComponents`. `id` lets a field point at it with
  `aria-describedby` (see `error_id/2`).
  """
  attr :id, :string, default: nil
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p id={@id} class="mt-1.5 flex items-center gap-1.5 text-sm text-danger">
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
        <h1 class="font-display text-2xl text-ink sm:text-3xl">
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="mt-2 max-w-prose text-base text-ink-muted text-pretty">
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
  Renders a table: sentence-case heads that never wrap, horizontal rules
  only, no outer border or card, full width. It scrolls sideways inside its
  own box when it can't fit.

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
    <div class="overflow-x-auto">
      <table class="w-full text-left text-sm">
        <thead class="border-b border-line-strong text-ink-muted">
          <tr>
            <th
              :for={col <- @col}
              class="py-2 pr-4 font-medium whitespace-nowrap last:pr-0"
            >
              {col[:label]}
            </th>
            <th :if={@action != []} class="py-2">
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>
        <tbody
          id={@id}
          phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}
          class="divide-y divide-line"
        >
          <tr
            :for={row <- @rows}
            id={@row_id && @row_id.(row)}
            class={[
              @row_click && "transition-[background-color] duration-(--motion-fast) hover:bg-sunk"
            ]}
          >
            <td
              :for={col <- @col}
              phx-click={@row_click && @row_click.(row)}
              class={["py-3 pr-4 text-ink last:pr-0", @row_click && "hover:cursor-pointer"]}
            >
              {render_slot(col, @row_item.(row))}
            </td>
            <td :if={@action != []} class="w-0 py-3 font-medium">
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
        <dt class="w-40 shrink-0 text-sm font-medium text-ink">{item.title}</dt>
        <dd class="min-w-0 text-sm text-ink-muted">{render_slot(item)}</dd>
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

  # JS transitions run on the motion tokens: the classes read the CSS
  # variable (zeroed under reduced motion) and `time` matches its value.
  @motion_fast 120
  @motion_base 220

  @doc false
  def motion_ms(:fast), do: @motion_fast
  def motion_ms(:base), do: @motion_base

  @doc """
  Shows the element(s) matching `selector` with a short fade and rise
  (`--motion-base`). Chains onto `js`.
  """
  @spec show(JS.t(), String.t()) :: JS.t()
  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: @motion_base,
      transition:
        {"transition-[opacity,transform] ease-out-soft duration-(--motion-base)",
         "opacity-0 translate-y-2", "opacity-100 translate-y-0"}
    )
  end

  @doc """
  Hides the element(s) matching `selector` with a short fade and drop
  (`--motion-fast`). Chains onto `js`.
  """
  @spec hide(JS.t(), String.t()) :: JS.t()
  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: @motion_fast,
      transition:
        {"transition-[opacity,transform] ease-in-soft duration-(--motion-fast)",
         "opacity-100 translate-y-0", "opacity-0 translate-y-2"}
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
