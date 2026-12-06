defmodule UformWeb.DomainLive do
  @moduledoc """
  A skill map for a field outside software (D14), on `/domain`. The learner
  names the field, the coach drafts the skills it takes
  (`Uform.Coach.draft_domain_pack/2`, in an async task that can run up to a
  minute), and the learner edits the draft and sees it planned on their own
  week as they go. It isn't a tab (`active={nil}`).

  "Draft a skill map" checks the topic first (`Uform.Coach.check_topic/1`),
  so bad text gets an inline error and no call, and a press while a draft
  runs is ignored, so one press makes one call. When the AI gives nothing
  usable, the badge says "Build it by hand" with the reason, and one blank
  row is there to fill in.

  The draft is a `Uform.Skills.Pack`, edited in `#pack-form`. Every change
  casts the form onto the drafted pack (`Uform.Skills.Pack.changeset/2`).
  Rows have no primary key, so each row carries its id, origin and
  prerequisites in hidden inputs, and rows are added and removed through the
  `skills_sort` and `skills_drop` params. A required field's error waits
  until the field is used; any other (a name already in the map, hours
  outside the level's range) shows at once, since the change that caused it
  may have been on another field. Adding a row focuses its name, and
  removing one focuses the next row's remove button, or "Add a skill".

  A valid map is planned with `Uform.Profiles.preview_pack/3` and shown as a
  graph (`UformWeb.SkillGraph.from_pack/1`), its study time, the finish date
  at the profile's pace and the steps in order; while the map has errors the
  preview waits. Profile changes re-plan it.
  """
  use UformWeb, :live_view

  alias Uform.Coach
  alias Uform.Coach.Result
  alias Uform.Profiles
  alias Uform.Skills.Pack
  alias UformWeb.{CoachText, CoreComponents, GraphLayout, PlanText, SkillGraph}

  @row_columns "md:grid-cols-[minmax(0,1fr)_9rem_5.5rem_1.5rem] md:gap-x-4"

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(
        page_title: "Skill map",
        status: :loading,
        pace: nil,
        draft: nil,
        draft_topic: nil,
        pack: nil,
        pack_form: nil,
        preview: nil
      )
      |> assign_topic("", nil)

    {:ok, if(connected?(socket), do: load(socket), else: socket)}
  end

  defp load(socket) do
    :ok = Profiles.subscribe(socket.assigns.current_scope)
    assign_profile(socket)
  end

  defp assign_profile(socket) do
    case Profiles.get_profile(socket.assigns.current_scope) do
      nil -> assign(socket, status: :no_profile, pace: nil)
      profile -> assign(socket, status: :ready, pace: profile.pace)
    end
  end

  @impl true
  def handle_event("topic_change", %{"topic" => topic}, socket) when is_binary(topic),
    do: {:noreply, assign_topic(socket, topic, nil)}

  def handle_event("topic_change", _params, socket), do: {:noreply, socket}

  def handle_event("draft", %{"topic" => topic}, socket) when is_binary(topic),
    do: {:noreply, draft(socket, topic)}

  def handle_event("draft", _params, socket), do: {:noreply, draft(socket, "")}

  def handle_event("validate", %{"pack" => params}, socket) when is_map(params),
    do: {:noreply, validate(socket, params)}

  def handle_event("validate", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async(:draft, {:ok, %Result{} = result}, socket),
    do: {:noreply, put_draft(socket, result)}

  # The topic is checked before the call, so this only guards a changed rule.
  def handle_async(:draft, {:ok, {:error, reason}}, socket) do
    %{draft_topic: topic} = socket.assigns
    {:noreply, socket |> assign(draft: nil) |> assign_topic(topic, topic_error(reason))}
  end

  # A crashed task (a coach bug) still leaves a map to build by hand.
  def handle_async(:draft, {:exit, _reason}, socket) do
    %{draft_topic: topic} = socket.assigns
    {:noreply, put_draft(socket, Coach.draft_fallback(topic, :unavailable))}
  end

  @impl true
  def handle_info({:profile_changed, _user_id}, socket) do
    socket = assign_profile(socket)

    case socket.assigns.pack_form do
      %Phoenix.HTML.Form{source: changeset, action: action} ->
        {:noreply, assign_pack(socket, changeset, action)}

      nil ->
        {:noreply, socket}
    end
  end

  ## Drafting

  defp assign_topic(socket, text, error) do
    errors = if error, do: [topic: {error, []}], else: []
    assign(socket, topic_form: to_form(%{"topic" => text}, errors: errors))
  end

  # Bad text gets an inline error and no call. A press while a draft runs,
  # or without a profile to plan on, is ignored. A shown map stays until a
  # new draft starts, so a stray press never loses the learner's edits.
  defp draft(%{assigns: %{draft: :loading}} = socket, _topic), do: socket
  defp draft(%{assigns: %{status: status}} = socket, _topic) when status != :ready, do: socket

  defp draft(socket, text) do
    case Coach.check_topic(text) do
      {:ok, topic} ->
        scope = socket.assigns.current_scope

        socket
        |> assign(draft: :loading, draft_topic: topic, pack: nil, pack_form: nil, preview: nil)
        |> assign_topic(topic, nil)
        |> start_async(:draft, fn -> Coach.draft_domain_pack(scope, topic) end,
          supervisor: Uform.TaskSupervisor
        )

      {:error, reason} ->
        socket
        |> assign_topic(text, topic_error(reason))
        |> push_event("focus", %{to: "#topic"})
    end
  end

  defp topic_error(:blank), do: "Name the field you want to learn, like underwater photography."
  defp topic_error(:too_long), do: "Keep it under 120 characters."

  defp put_draft(socket, %Result{value: %Pack{} = pack} = result) do
    socket
    |> assign(draft: result, pack: pack)
    |> assign_pack(Pack.changeset(pack, %{}), nil)
  end

  ## Editing

  # Cast onto the drafted pack, never `%Pack{}`: the form carries the rows,
  # the pack keeps the topic, title and kind.
  defp validate(%{assigns: %{pack: %Pack{} = pack}} = socket, params) do
    socket
    |> assign_pack(Pack.changeset(pack, params), :validate)
    |> focus_after(params)
  end

  defp validate(socket, _params), do: socket

  # A fresh draft's form has no action, so it shows no errors: a blank row
  # waits to be filled in. From the first change it is `:validate`.
  defp assign_pack(socket, changeset, action) do
    assign(socket,
      pack_form: to_form(changeset, action: action),
      preview: preview(socket, changeset)
    )
  end

  # A valid map planned on the learner's week; nil while it has errors (they
  # show in the form), or once the profile is gone.
  defp preview(socket, changeset) do
    %{current_scope: scope, today: today} = socket.assigns

    with {:ok, pack} <- Ecto.Changeset.apply_action(changeset, :preview),
         {:ok, outcome} <- Profiles.preview_pack(scope, pack, today) do
      {nodes, edges} = SkillGraph.from_pack(pack)
      %{outcome: outcome, layout: GraphLayout.layout(nodes, edges)}
    else
      {:error, %Ecto.Changeset{}} -> nil
      {:error, :no_profile} -> nil
      {:error, {:cycle, _keys}} -> nil
    end
  end

  # The control that had focus is gone or moved: an added row's name takes
  # it, and a removed row hands it to the next row's remove button, or to
  # "Add a skill" after the last.
  defp focus_after(socket, params) do
    count = socket.assigns.pack_form.source |> Ecto.Changeset.get_field(:skills) |> length()

    case {added?(params), dropped(params)} do
      {true, _} -> focus(socket, "#pack-skill-#{count - 1}-name")
      {false, i} when is_integer(i) and i < count -> focus(socket, "#remove-pack-skill-#{i}")
      {false, i} when is_integer(i) -> focus(socket, "#add-pack-skill")
      {false, nil} -> socket
    end
  end

  defp focus(socket, selector), do: push_event(socket, "focus", %{to: selector})

  defp added?(%{"skills_sort" => sort}) when is_list(sort), do: "new" in sort
  defp added?(_params), do: false

  # The index a remove button sent; the hidden empty input always sends "".
  defp dropped(%{"skills_drop" => drop}) when is_list(drop),
    do: Enum.find_value(drop, &whole/1)

  defp dropped(_params), do: nil

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={nil}>
      <.header>
        A skill map for another field
        <:subtitle>
          Name a field outside software and the coach drafts the skills it takes.
          Check them, and see how long they'd take on your week.
        </:subtitle>
      </.header>

      <%= case @status do %>
        <% :loading -> %>
          <.topic_skeleton />
        <% :no_profile -> %>
          <.setup_needed status={:no_profile}>
            uform plans a skill map on your week, so tell it about you first.
          </.setup_needed>
        <% :ready -> %>
          <.topic_form form={@topic_form} loading?={@draft == :loading} />

          <div id="draft-live" aria-live="polite">
            <.draft_loading :if={@draft == :loading} />
            <.draft_head :if={match?(%Result{}, @draft)} result={@draft} />
          </div>

          <div :if={@pack_form} class="space-y-12">
            <.pack_editor form={@pack_form} />
            <.pack_preview preview={@preview} pace={@pace} today={@today} />
          </div>
      <% end %>
    </Layouts.app>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :loading?, :boolean, required: true

  # The screen's one primary action. While a draft runs it keeps its colour
  # with a turning arrow and aria-busy, so focus stays on it.
  defp topic_form(assigns) do
    ~H"""
    <.form for={@form} id="topic-form" phx-change="topic_change" phx-submit="draft">
      <.input
        field={@form[:topic]}
        label="Field to learn"
        hint="A sport, a craft, a language: anything outside software."
        placeholder="Underwater photography"
        maxlength="120"
        autocomplete="off"
      />
      <.button
        type="submit"
        id="draft-pack"
        variant="primary"
        aria-busy={to_string(@loading?)}
        data-busy-server
        class={@loading? && "cursor-progress"}
      >
        <.icon
          :if={@loading?}
          name="hero-arrow-path-mini"
          class="size-4 shrink-0 motion-safe:animate-spin"
        /> Draft a skill map
      </.button>
    </.form>
    """
  end

  # The draft in its loaded shape: the head with its badge, then a ledger of
  # rows, so nothing jumps when the map arrives.
  defp draft_loading(assigns) do
    assigns = assign(assigns, row_columns: @row_columns)

    ~H"""
    <section id="draft-loading" class="mt-10">
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div class="skeleton h-6 w-56 max-w-full" aria-hidden="true" />
        <.ai_badge id="draft-badge" status={:loading} label="Drafting" />
      </div>
      <p class="mt-1 text-sm text-ink-muted">Drafting takes up to a minute.</p>
      <div class="mt-3 rounded-card border border-line bg-surface" aria-hidden="true">
        <div class={[@row_columns, "hidden px-4 pt-3 text-sm text-ink-muted sm:px-5 md:grid"]}>
          <span>Skill</span>
          <span>Level</span>
          <span>Hours</span>
        </div>
        <div class="divide-y divide-line">
          <div
            :for={_ <- 1..6}
            data-skeleton="row"
            class={[
              "grid grid-cols-[minmax(0,1fr)_auto] items-end gap-x-3 gap-y-2 px-4 py-3 sm:px-5",
              @row_columns
            ]}
          >
            <div class="skeleton h-11 md:h-10" />
            <div class="col-span-2 row-start-2 grid grid-cols-2 gap-3 md:contents">
              <div :for={col <- ["md:col-start-2", "md:col-start-3"]} class={[col, "md:row-start-1"]}>
                <div class="skeleton mb-1 h-3 w-10 md:hidden" />
                <div class="skeleton h-11 md:h-10" />
              </div>
            </div>
            <div class="col-start-2 row-start-1 flex h-11 items-center md:col-start-4 md:h-10 md:justify-end">
              <div class="skeleton size-6" />
            </div>
          </div>
        </div>
      </div>
    </section>
    """
  end

  attr :result, Result, required: true

  # The map's title and where it came from: the AI's draft, or a map to
  # build by hand with why the AI gave none.
  defp draft_head(assigns) do
    ~H"""
    <div class="mt-10">
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <h2 id="pack-title" class="text-lg text-ink wrap-break-word">{@result.value.title}</h2>
        <%= if @result.status == :ai do %>
          <.ai_badge id="draft-badge" status={:ai} />
        <% else %>
          <.ai_badge
            id="draft-badge"
            status={:fallback}
            label="Build it by hand"
            reason={@result.reason && CoachText.reason(@result.reason)}
          />
        <% end %>
      </div>
      <p class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
        <%= if @result.status == :ai do %>
          Check each skill, the level to reach and the hours a beginner needs. The plan below follows every change.
        <% else %>
          Add the skills this field takes, each with the level to reach and the hours a beginner needs.
        <% end %>
      </p>
    </div>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true

  # The map as a ledger of editable rows on one surface, column heads from
  # md, "Add a skill" at its foot, and what's wrong with the map as a whole
  # under it.
  defp pack_editor(assigns) do
    rows = Ecto.Changeset.get_field(assigns.form.source, :skills)

    assigns =
      assign(assigns,
        count: length(rows),
        max: Pack.max_skills(),
        names: Map.new(rows, &{&1.id, &1.name}),
        row_columns: @row_columns
      )

    ~H"""
    <.form for={@form} id="pack-form" phx-change="validate" phx-submit="validate" class="mt-3">
      <div class="rounded-card border border-line bg-surface">
        <div
          :if={@count > 0}
          class={[@row_columns, "hidden px-4 pt-3 text-sm text-ink-muted sm:px-5 md:grid"]}
          aria-hidden="true"
        >
          <span>Skill</span>
          <span>Level</span>
          <span>Hours</span>
        </div>
        <ul id="pack-skills" class="divide-y divide-line">
          <.inputs_for :let={row} field={@form[:skills]} skip_hidden skip_persistent_id>
            <.pack_row form={row} names={@names} />
          </.inputs_for>
        </ul>
        <div class={[
          "flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-3 sm:px-5",
          @count > 0 && "border-t border-line"
        ]}>
          <.button
            type="button"
            id="add-pack-skill"
            size="sm"
            name="pack[skills_sort][]"
            value="new"
            phx-click={JS.dispatch("change")}
            disabled={@count >= @max}
          >
            <.icon name="hero-plus-mini" class="size-4" /> Add a skill
          </.button>
          <p id="pack-count" class="text-sm text-ink-muted">
            {@count} of {@max} skills
          </p>
        </div>
      </div>
      <input type="hidden" name="pack[skills_drop][]" />
      <div :if={@form.errors != []} id="pack-errors" role="alert" class="mt-3">
        <.error :for={{_field, error} <- @form.errors}>{translate_error(error)}</.error>
      </div>
    </.form>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :names, :map, required: true, doc: "each row's name by its id"

  # One skill as a dense row: from md one line (name, level, hours, remove)
  # under the column heads, the skills it builds on under the name; on
  # phones the level and hours take a second line. Errors run under the
  # whole row, in words that say what to fix.
  defp pack_row(assigns) do
    %{form: form, names: names} = assigns
    id = "pack-skill-#{form.index}"
    requires = form[:requires].value || []

    assigns =
      assign(assigns,
        id: id,
        name: form[:name].value,
        requires: requires,
        builds_on: requires |> Enum.map(&names[&1]) |> Enum.reject(&blank?/1),
        name_errors: shown_errors(form[:name]),
        hours_errors: shown_errors(form[:hours]),
        hours_hint: hours_hint(form[:level].value),
        row_columns: @row_columns
      )

    ~H"""
    <li
      id={@id}
      class={[
        "grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-3 gap-y-2 px-4 py-3 sm:px-5",
        @row_columns
      ]}
    >
      <input type="hidden" name="pack[skills_sort][]" value={@form.index} />
      <input type="hidden" name={@form[:id].name} value={@form[:id].value} />
      <input type="hidden" name={@form[:origin].name} value={@form[:origin].value} />
      <input :for={id <- @requires} type="hidden" name={@form[:requires].name <> "[]"} value={id} />

      <div class="col-start-1 row-start-1 min-w-0">
        <label for={"#{@id}-name"} class="sr-only">Skill name</label>
        <div class="[&>div]:mb-0">
          <.input
            type="text"
            id={"#{@id}-name"}
            name={@form[:name].name}
            value={@name}
            errors={@name_errors}
            inline_errors={false}
            placeholder="Skill name"
            maxlength="60"
            autocomplete="off"
            phx-debounce="300"
          />
        </div>
        <p
          :if={@builds_on != []}
          id={"#{@id}-requires"}
          class="mt-1.5 text-sm text-ink-muted text-pretty wrap-break-word"
        >
          Builds on {PlanText.join(@builds_on)}
        </p>
      </div>

      <div class="col-span-2 row-start-2 grid grid-cols-2 gap-3 md:contents">
        <div class="min-w-0 md:col-start-2 md:row-start-1 [&>div]:mb-0">
          <label for={"#{@id}-level"} class="mb-1 block text-xs text-ink-muted md:sr-only">
            Level
          </label>
          <.input
            type="select"
            id={"#{@id}-level"}
            field={@form[:level]}
            options={for level <- 1..4, do: {Format.level_name(level), level}}
          />
        </div>
        <div class="min-w-0 md:col-start-3 md:row-start-1 [&>div]:mb-0">
          <label for={"#{@id}-hours"} class="mb-1 block text-xs text-ink-muted md:sr-only">
            Hours
          </label>
          <.input
            type="number"
            id={"#{@id}-hours"}
            name={@form[:hours].name}
            value={@form[:hours].value}
            errors={@hours_errors}
            inline_errors={false}
            placeholder={@hours_hint}
            min="1"
            step="1"
            inputmode="numeric"
            phx-debounce="300"
          />
        </div>
      </div>

      <div class="col-start-2 row-start-1 flex h-10 items-center max-sm:h-11 md:col-start-4 md:justify-end">
        <.remove_button
          id={"remove-#{@id}"}
          label={"Remove #{if blank?(@name), do: "this skill", else: @name}"}
          name="pack[skills_drop][]"
          value={@form.index}
          phx-click={JS.dispatch("change")}
        />
      </div>

      <div :if={@name_errors != [] or @hours_errors != []} class="col-span-full">
        <.error
          :for={{msg, i} <- Enum.with_index(@name_errors)}
          id={CoreComponents.error_id("#{@id}-name", i)}
        >
          {msg}
        </.error>
        <.error
          :for={{msg, i} <- Enum.with_index(@hours_errors)}
          id={CoreComponents.error_id("#{@id}-hours", i)}
        >
          {msg}
        </.error>
      </div>
    </li>
    """
  end

  # A required field's error waits until the field is used; any other shows
  # at once: a name already in the map, or hours a level change put out of
  # range, come from a change on another field.
  defp shown_errors(%Phoenix.HTML.FormField{errors: errors} = field) do
    used? = Phoenix.Component.used_input?(field)

    for {_msg, opts} = error <- errors,
        used? or opts[:validation] != :required,
        do: translate_error(error)
  end

  # The level's hours range as the hours field's placeholder ("3–16").
  defp hours_hint(level) do
    case whole(level) do
      level when level in 1..4 ->
        first..last//_ = Pack.hours_range(level)
        "#{first}–#{last}"

      _ ->
        nil
    end
  end

  # A whole number from a form value (params are untrusted), or nil.
  defp whole(n) when is_integer(n) and n >= 0, do: n

  defp whole(text) when is_binary(text) do
    case Integer.parse(text) do
      {n, ""} when n >= 0 -> n
      _ -> nil
    end
  end

  defp whole(_value), do: nil

  defp blank?(text), do: not is_binary(text) or String.trim(text) == ""

  attr :preview, :map, default: nil, doc: "`%{outcome, layout}`, or nil while the map has errors"
  attr :pace, :atom, default: nil
  attr :today, Date, required: true

  # The map planned on the learner's week: the figures, the graph, then the
  # steps in the order the plan takes them.
  defp pack_preview(%{preview: nil} = assigns) do
    ~H"""
    <section id="pack-preview" aria-labelledby="pack-preview-title">
      <h2 id="pack-preview-title" class="text-lg text-ink">On your week</h2>
      <p
        id="pack-preview-waiting"
        class="mt-3 rounded-card border border-dashed border-line px-4 py-4 text-sm text-ink-muted text-pretty sm:px-5"
      >
        The plan shows here once every skill has a name and hours, and nothing above needs fixing.
      </p>
    </section>
    """
  end

  defp pack_preview(assigns) do
    %{outcome: %{plan: plan, paces: paces}, layout: layout} = assigns.preview
    schedule = assigns.pace && PlanText.schedule_at(paces, assigns.pace)

    # the same for every step: years of experience scale them all alike
    factor =
      case plan.steps do
        [step | _] -> step.experience_factor
        [] -> 1.0
      end

    assigns =
      assign(assigns,
        steps: plan.steps,
        total_minutes: plan.total_minutes,
        finish_on: schedule && schedule.finish_on,
        factor: factor,
        layout: layout
      )

    ~H"""
    <section id="pack-preview" aria-labelledby="pack-preview-title">
      <h2 id="pack-preview-title" class="text-lg text-ink">On your week</h2>
      <dl class="mt-3 grid grid-cols-2 border-y border-line sm:grid-cols-[1fr_1fr_1.25fr]">
        <.stat id="pack-skill-count" label="Skills" class="py-4 pr-4 sm:pr-6">
          <.reading text={to_string(length(@steps))} />
        </.stat>
        <.stat id="pack-total" label="Study time" class="border-l border-line py-4 pl-4 sm:px-6">
          <.reading minutes={@total_minutes} />
          <:extra :if={@factor != 1.0}>
            <.experience_note factor={@factor} class="text-sm text-ink-muted" />
          </:extra>
        </.stat>
        <.stat
          id="pack-finish"
          label="Finish"
          detail={@pace && "#{Format.pace(@pace)} pace"}
          class="col-span-2 border-t border-line py-4 sm:col-span-1 sm:border-t-0 sm:border-l sm:pl-6"
        >
          <%= if @finish_on do %>
            <.reading text={Format.date(@finish_on, @today)} />
          <% else %>
            <span class="text-base text-ink-muted">No study time</span>
          <% end %>
        </.stat>
      </dl>

      <.pack_graph :if={@layout.nodes != []} layout={@layout} />

      <h3 class="mt-8 text-base font-medium text-ink">In this order</h3>
      <ol id="pack-steps" class="mt-2 divide-y divide-line border-y border-line">
        <li
          :for={step <- @steps}
          id={"pack-step-#{step.key}"}
          class="flex gap-3 py-2.5 text-sm text-ink"
        >
          <span class="w-6 shrink-0 text-right text-ink-muted tabular-nums">{step.position}</span>
          <span class="min-w-0 wrap-break-word">{step.name}</span>
        </li>
      </ol>
    </section>
    """
  end

  attr :layout, GraphLayout, required: true

  # As on Gaps: the graph keeps its size, and from lg its panel alone may
  # overhang the column on both sides, sized to the graph (its width, 2 x
  # 20 px padding and the border), up to the wide column's 61rem. Where it
  # can't fit it scrolls sideways in the panel, and the caption says so.
  defp pack_graph(assigns) do
    assigns =
      assign(assigns,
        columns: GraphLayout.columns(assigns.layout),
        figure_width: assigns.layout.width + 42
      )

    ~H"""
    <div class="mt-6">
      <p
        :if={@columns > 1}
        id="pack-graph-hint"
        class={[
          "mb-2 hidden items-center gap-1.5 text-sm text-ink-muted",
          "max-sm:flex",
          @columns > 3 && "sm:max-lg:flex",
          @columns > 4 && "lg:flex"
        ]}
      >
        <.icon name="hero-arrows-right-left-mini" class="size-4 shrink-0 text-ink-faint" />
        Scroll sideways to see all {@columns} columns.
      </p>
      <.panel
        class="lg:ml-[calc((100%_-_var(--graph-figure))/2)] lg:w-(--graph-figure)"
        style={"--graph-figure: clamp(100%, #{@figure_width}px, 61rem)"}
      >
        <.skill_graph
          id="pack-graph"
          layout={@layout}
          label="This skill map as a graph"
          class="rounded-card p-4 sm:p-5"
        />
      </.panel>
    </div>
    """
  end

  # The topic form's shape while the page connects.
  defp topic_skeleton(assigns) do
    ~H"""
    <div aria-hidden="true">
      <div class="skeleton h-4 w-28" />
      <div class="skeleton mt-2 h-3.5 w-72 max-w-full" />
      <div class="skeleton mt-2 h-10 w-full max-sm:h-11" />
      <div class="skeleton mt-4 h-10 w-40" />
    </div>
    """
  end
end
