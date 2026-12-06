defmodule UformWeb.DomainLive do
  @moduledoc """
  A skill map for a field outside software (D14), on `/domain`. The learner
  names the field, the coach drafts the skills it takes
  (`Uform.Coach.draft_domain_pack/2`, in an async task that can run up to a
  minute), and the learner edits the draft and sees it planned on their own
  week as they go. It sits under Profile (`active={:profile}`), whose goal
  step links here. When the goal is already a skill map, a note above the
  topic says so, with a link to Path.

  Drafting checks the topic first (`Uform.Coach.check_topic/1`), so bad
  text gets an inline error and no call, and a press while a draft runs is
  ignored, so one press makes one call. While no map exists "Draft a skill
  map" is the screen's primary action; once one does, the button is a
  secondary "Draft again" that asks first in a sheet, since a new draft
  replaces the map and the learner's edits. While a draft runs, the topic is
  read-only, a line counts the seconds (a tick a second, never announced),
  and "Cancel" stops it and brings back what was there before. When the AI
  gives nothing usable, the badge says "No AI draft" with the reason, and
  one blank row is there to fill in. One status region outside the draft
  announces when a draft starts and how it ended.

  The draft is a `Uform.Skills.Pack`, edited in `#pack-form`. Every change
  casts the form onto the drafted pack (`Uform.Skills.Pack.changeset/2`).
  Rows have no primary key, so each row carries its id, origin and
  prerequisites in hidden inputs, and rows are added and removed through the
  `skills_sort` and `skills_drop` params. Params are untrusted: a value of
  the wrong shape renders as empty, never crashes the page. A required
  field's error waits until the field is used; any other (a name already in
  the map, hours outside the level's range) shows at once, since the change
  that caused it may have been on another field. Adding a row focuses its
  name, and removing one focuses the next row's remove button, or "Add a
  skill".

  A valid map is planned with `Uform.Profiles.preview_pack/3` (with no
  experience factor: years as a developer don't count in another field) and
  shown as its study time, the finish date at the profile's pace, a graph
  whose boxes give each step's estimate (`UformWeb.SkillGraph.from_pack/2`,
  names on two lines; no graph for a map without prerequisites), and the
  steps in order with their estimates. While the map has errors the last
  valid preview stays, dimmed, with a line saying what it waits on. Below
  `sm` a bar pinned above the tab bar repeats the study time and finish, so
  the plan is in view while editing. Profile changes re-plan it.

  Under the plan, "Make it my goal", the screen's one primary once a map
  exists, saves the map (`Uform.Profiles.adopt_pack/2`), plans the path
  (`Uform.Paths.generate/2`) and goes to Path. Only the map the plan shows
  is saved: while the map has errors or a row waits to be filled in, the
  button is disabled with the reason beside it, and a press that gets
  through anyway, or a second press once saved, changes nothing. The line
  beside it names the goal it replaces. When saving fails, the map stays,
  with the error under the button.
  """
  use UformWeb, :live_view

  alias Phoenix.HTML.FormData
  alias Uform.Coach
  alias Uform.Coach.Result
  alias Uform.{Paths, Profiles}
  alias Uform.Profiles.Goal
  alias Uform.Skills.Pack
  alias UformWeb.{CoachText, CoreComponents, GraphLayout, PlanText, SkillGraph}

  @row_columns "md:grid-cols-[minmax(0,1fr)_9rem_5.5rem_1.5rem] md:gap-x-4"
  @tick_ms 1_000

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(
        page_title: "Skill map",
        status: :loading,
        pace: nil,
        goal_title: nil,
        goal_map?: false,
        draft: nil,
        draft_topic: nil,
        confirm_redraft: nil,
        previous: nil,
        draft_seconds: 0,
        tick_timer: nil,
        announce: "",
        pack: nil,
        pack_form: nil,
        preview: nil,
        preview_stale?: false,
        stale_note: nil,
        adopt_error: nil,
        adopted?: false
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
      nil ->
        assign(socket, status: :no_profile, pace: nil, goal_title: nil, goal_map?: false)

      %{active_goal: goal} = profile ->
        assign(socket,
          status: :ready,
          pace: profile.pace,
          goal_title: goal && goal.title,
          goal_map?: match?(%Goal{source: :pack}, goal)
        )
    end
  end

  @impl true
  def handle_event("topic_change", %{"topic" => topic}, socket) when is_binary(topic),
    do: {:noreply, assign_topic(socket, topic, nil)}

  def handle_event("topic_change", _params, socket), do: {:noreply, socket}

  def handle_event("draft", %{"topic" => topic}, socket) when is_binary(topic),
    do: {:noreply, draft(socket, topic)}

  def handle_event("draft", _params, socket), do: {:noreply, draft(socket, "")}

  def handle_event("confirm_redraft", _params, socket) do
    case socket.assigns.confirm_redraft do
      topic when is_binary(topic) ->
        {:noreply,
         socket |> assign(confirm_redraft: nil) |> start_draft(topic) |> focus("#draft-pack")}

      nil ->
        {:noreply, socket}
    end
  end

  # The sheet opened from a submit, so it has nothing to hand focus back
  # to: the topic's button takes it, on either answer.
  def handle_event("keep_map", _params, socket),
    do: {:noreply, socket |> assign(confirm_redraft: nil) |> focus("#draft-pack")}

  def handle_event("cancel_draft", _params, %{assigns: %{draft: :loading}} = socket) do
    socket =
      socket
      |> cancel_async(:draft)
      |> stop_tick()
      |> restore_previous()
      |> assign(announce: "Drafting cancelled.")
      |> focus("#draft-pack")

    {:noreply, socket}
  end

  def handle_event("cancel_draft", _params, socket), do: {:noreply, socket}

  def handle_event("validate", %{"pack" => params}, socket) when is_map(params),
    do: {:noreply, validate(socket, params)}

  def handle_event("validate", _params, socket), do: {:noreply, socket}

  def handle_event("adopt_pack", _params, socket), do: {:noreply, adopt(socket)}

  # Only the draft that is running counts: once it is cancelled, a result
  # that was already on its way (or the cancel's own exit) changes nothing.
  @impl true
  def handle_async(:draft, _result, %{assigns: %{draft: draft}} = socket) when draft != :loading,
    do: {:noreply, socket}

  def handle_async(:draft, {:ok, %Result{} = result}, socket),
    do: {:noreply, socket |> stop_tick() |> put_draft(result)}

  # The topic is checked before the call, so this only guards a changed rule.
  def handle_async(:draft, {:ok, {:error, reason}}, socket) do
    %{draft_topic: topic} = socket.assigns

    {:noreply,
     socket
     |> stop_tick()
     |> restore_previous()
     |> assign_topic(topic, topic_error(reason))}
  end

  # A crashed task (a coach bug) still leaves a map to build by hand.
  def handle_async(:draft, {:exit, _reason}, socket) do
    %{draft_topic: topic} = socket.assigns
    {:noreply, socket |> stop_tick() |> put_draft(Coach.draft_fallback(topic, :unavailable))}
  end

  @impl true
  def handle_info(:draft_tick, %{assigns: %{draft: :loading}} = socket),
    do: {:noreply, socket |> update(:draft_seconds, &(&1 + 1)) |> schedule_tick()}

  def handle_info(:draft_tick, socket), do: {:noreply, socket}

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
  # or without a profile to plan on, is ignored. With a map on the page, a
  # good topic asks first (`confirm_redraft`), so one press never loses it.
  defp draft(%{assigns: %{draft: :loading}} = socket, _topic), do: socket
  defp draft(%{assigns: %{status: status}} = socket, _topic) when status != :ready, do: socket

  defp draft(socket, text) do
    case {Coach.check_topic(text), socket.assigns.draft} do
      # The submit hands focus back to the button that sent it, after the
      # sheet's own focus; the "focus" event waits a frame, so it lands.
      {{:ok, topic}, %Result{}} ->
        socket
        |> assign_topic(topic, nil)
        |> assign(confirm_redraft: topic)
        |> focus("#keep-map")

      {{:ok, topic}, nil} ->
        start_draft(socket, topic)

      {{:error, reason}, _draft} ->
        socket
        |> assign_topic(text, topic_error(reason))
        |> focus("#topic")
    end
  end

  defp topic_error(:blank), do: "Name the field you want to learn, like underwater photography."
  defp topic_error(:too_long), do: "Keep it under 120 characters."

  # What was on the page goes aside, so Cancel can bring it back.
  defp start_draft(socket, topic) do
    scope = socket.assigns.current_scope
    previous = if socket.assigns.draft, do: Map.take(socket.assigns, previous_keys())

    socket
    |> assign(
      draft: :loading,
      draft_topic: topic,
      previous: previous,
      draft_seconds: 0,
      announce: "Drafting your skill map. Drafting takes up to a minute.",
      pack: nil,
      pack_form: nil,
      preview: nil,
      preview_stale?: false,
      adopt_error: nil
    )
    |> assign_topic(topic, nil)
    |> schedule_tick()
    |> start_async(:draft, fn -> Coach.draft_domain_pack(scope, topic) end,
      supervisor: Uform.TaskSupervisor
    )
  end

  defp previous_keys,
    do: [:draft, :draft_topic, :pack, :pack_form, :preview, :preview_stale?, :stale_note]

  defp restore_previous(%{assigns: %{previous: %{} = previous}} = socket),
    do: socket |> assign(previous) |> assign(previous: nil)

  defp restore_previous(socket), do: assign(socket, draft: nil, previous: nil)

  # One timer at a time: a new one replaces any still pending.
  defp schedule_tick(socket) do
    socket = stop_tick(socket)
    assign(socket, tick_timer: Process.send_after(self(), :draft_tick, @tick_ms))
  end

  defp stop_tick(%{assigns: %{tick_timer: timer}} = socket) do
    if timer, do: Process.cancel_timer(timer)
    assign(socket, tick_timer: nil)
  end

  defp put_draft(socket, %Result{value: %Pack{} = pack} = result) do
    socket
    |> assign(draft: result, pack: pack, previous: nil, preview: nil, announce: announce(result))
    |> assign_pack(Pack.changeset(pack, %{}), nil)
  end

  defp announce(%Result{status: :ai, value: pack}),
    do: "Skill map drafted, with #{Format.count(length(pack.skills), "skill")}."

  defp announce(%Result{reason: reason}) do
    "No AI draft (#{CoachText.reason(reason || :unavailable)}). " <>
      "Draft again, or add the skills yourself."
  end

  ## Editing

  # Cast onto the drafted pack, never `%Pack{}`: the form carries the rows,
  # the pack keeps the topic, title and kind.
  defp validate(%{assigns: %{pack: %Pack{} = pack}} = socket, params) do
    socket
    |> assign(adopt_error: nil)
    |> assign_pack(Pack.changeset(pack, params), :validate)
    |> focus_after(params)
  end

  defp validate(socket, _params), do: socket

  # A fresh draft's form has no action, so it shows no errors: a blank row
  # waits to be filled in. From the first change it is `:validate`. A map
  # with errors keeps the last valid preview, marked stale.
  defp assign_pack(socket, changeset, action) do
    form = to_form(changeset, action: action)

    case preview(socket, changeset) do
      nil ->
        assign(socket,
          pack_form: form,
          preview_stale?: socket.assigns.preview != nil,
          stale_note: if(visible_errors?(form), do: :fix, else: :new_skill)
        )

      preview ->
        assign(socket, pack_form: form, preview: preview, preview_stale?: false, stale_note: nil)
    end
  end

  # A valid map planned on the learner's week; nil while it has errors (they
  # show in the form), or once the profile is gone.
  defp preview(socket, changeset) do
    %{current_scope: scope, today: today} = socket.assigns

    with {:ok, pack} <- Ecto.Changeset.apply_action(changeset, :preview),
         {:ok, outcome} <- Profiles.preview_pack(scope, pack, today) do
      %{plan: plan} = outcome
      minutes = Map.new(plan.steps ++ plan.skipped, &{&1.key, &1.minutes})
      {nodes, edges} = SkillGraph.from_pack(pack, minutes)
      %{outcome: outcome, layout: GraphLayout.layout(nodes, edges, label_lines: 2)}
    else
      {:error, %Ecto.Changeset{}} -> nil
      {:error, :no_profile} -> nil
      {:error, {:cycle, _keys}} -> nil
    end
  end

  # Whether the learner can see what's wrong: a map-level error, or a row
  # error `shown_errors/1` shows. Otherwise the map only waits on a new row.
  defp visible_errors?(%Phoenix.HTML.Form{errors: [_ | _]}), do: true

  defp visible_errors?(form) do
    form.source
    |> FormData.to_form(form, :skills, [])
    |> Enum.any?(fn row ->
      Enum.any?([:name, :level, :hours], &(shown_errors(row[&1]) != []))
    end)
  end

  # The control that had focus is gone or moved: an added row's name takes
  # it (the whole row scrolled into view), and a removed row hands it to the
  # next row's remove button, or to "Add a skill" after the last.
  defp focus_after(socket, params) do
    count = socket.assigns.pack_form.source |> Ecto.Changeset.get_field(:skills) |> length()

    case {added?(params), dropped(params)} do
      {true, _} -> reveal(socket, "#pack-skill-#{count - 1}-name", "#pack-skill-#{count - 1}")
      {false, i} when is_integer(i) and i < count -> focus(socket, "#remove-pack-skill-#{i}")
      {false, i} when is_integer(i) -> focus(socket, "#add-pack-skill")
      {false, nil} -> socket
    end
  end

  defp focus(socket, selector), do: push_event(socket, "focus", %{to: selector})

  # Focus `selector` and scroll its whole `row` into view: on a phone the
  # summary bar is pinned over the page's foot, and the page's scroll
  # padding (app.css) keeps the row clear of it.
  defp reveal(socket, selector, row),
    do: push_event(socket, "focus", %{to: selector, reveal: row})

  defp added?(%{"skills_sort" => sort}) when is_list(sort), do: "new" in sort
  defp added?(_params), do: false

  # The index a remove button sent; the hidden empty input always sends "".
  defp dropped(%{"skills_drop" => drop}) when is_list(drop),
    do: Enum.find_value(drop, &whole/1)

  defp dropped(_params), do: nil

  ## Making it the goal

  # Only the map the plan shows is saved. A press while it waits on a fix
  # or a new row, or once the map is saved, changes nothing.
  defp adopt(%{assigns: %{adopted?: true}} = socket), do: socket

  defp adopt(socket) do
    %{current_scope: scope, pack_form: form} = socket.assigns

    with true <- adoptable?(socket.assigns),
         {:ok, pack} <- Ecto.Changeset.apply_action(form.source, :adopt),
         before = latest_version(scope),
         {:ok, _goal} <- Profiles.adopt_pack(scope, pack) do
      socket |> assign(adopted?: true) |> plan_goal(before)
    else
      false ->
        socket

      {:error, :no_profile} ->
        assign_profile(socket)

      {:error, %Ecto.Changeset{}} ->
        assign(socket, adopt_error: "This map couldn't be saved as your goal. Try again.")
    end
  end

  # The map is the goal now; without a path it stays on the page, so a
  # second press saves it again and plans it.
  defp plan_goal(socket, before) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.generate(scope, today) do
      {:ok, path} ->
        socket
        |> put_flash(:info, PlanText.replanned("Made it your goal", before, path.version))
        |> push_navigate(to: ~p"/path")

      {:error, _reason} ->
        assign(socket,
          adopted?: false,
          adopt_error: "Made it your goal, but the path couldn't be planned. Try again."
        )
    end
  end

  defp latest_version(scope) do
    case Paths.list_versions(scope) do
      [latest | _] -> latest.version
      [] -> nil
    end
  end

  # The plan on the page is the map's own: it has no errors and no row
  # waiting to be filled in.
  defp adoptable?(%{preview: preview, preview_stale?: stale?}), do: preview != nil and not stale?

  ## Rendering

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        has_map?: match?(%Result{}, assigns.draft) or assigns.previous != nil,
        edited?: match?(%Phoenix.HTML.Form{action: :validate}, assigns.pack_form)
      )

    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      chaos={@chaos}
      active={:profile}
      width="medium"
    >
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
          <p
            :if={@goal_map?}
            id="current-map"
            class="mb-6 max-w-xl rounded-card bg-sunk px-4 py-3 text-sm text-ink-muted wrap-break-word"
          >
            Your goal is the skill map <span class="font-medium text-ink">{@goal_title}</span>.
            <.text_link id="current-map-path" navigate={~p"/path"}>See your path</.text_link>
          </p>
          <.topic_form form={@topic_form} loading?={@draft == :loading} has_map?={@has_map?} />
          <p id="draft-announce" role="status" class="sr-only">{@announce}</p>

          <.draft_loading :if={@draft == :loading} seconds={@draft_seconds} />
          <.draft_head :if={match?(%Result{}, @draft)} result={@draft} />

          <div :if={@pack_form}>
            <.pack_editor form={@pack_form} />
            <.summary_bar
              :if={@preview}
              preview={@preview}
              pace={@pace}
              today={@today}
              stale?={@preview_stale?}
            />
            <.pack_preview
              preview={@preview}
              pace={@pace}
              today={@today}
              stale?={@preview_stale?}
              stale_note={@stale_note}
            />
            <.adopt_row
              adoptable?={adoptable?(assigns)}
              stale_note={@stale_note}
              goal_title={@goal_title}
              error={@adopt_error}
            />
          </div>

          <.redraft_sheet :if={@confirm_redraft} topic={@confirm_redraft} edited?={@edited?} />
      <% end %>
    </Layouts.app>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :loading?, :boolean, required: true
  attr :has_map?, :boolean, required: true

  # While no map exists, "Draft a skill map" is the screen's one primary;
  # once one does, it is a secondary "Draft again" that asks first. While a
  # draft runs the button keeps its colour with a turning arrow and
  # aria-busy, so focus stays on it, and "Cancel" stands beside it.
  defp topic_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="topic-form"
      phx-change="topic_change"
      phx-submit="draft"
      class="max-w-xl"
    >
      <.input
        field={@form[:topic]}
        label="Field to learn"
        hint="A sport, a craft, a language: anything outside software."
        placeholder="Underwater photography"
        maxlength="120"
        autocomplete="off"
        readonly={@loading?}
      />
      <div class="flex flex-wrap items-center gap-2">
        <.button
          type="submit"
          id="draft-pack"
          variant={if @has_map?, do: "secondary", else: "primary"}
          aria-busy={to_string(@loading?)}
          data-busy-server
          class={@loading? && "cursor-progress"}
        >
          <.icon
            :if={@loading?}
            name="hero-arrow-path-mini"
            class="size-4 shrink-0 motion-safe:animate-spin"
          />
          {if @has_map?, do: "Draft again", else: "Draft a skill map"}
        </.button>
        <.button
          :if={@loading?}
          type="button"
          id="cancel-draft"
          variant="ghost"
          phx-click="cancel_draft"
        >
          Cancel
        </.button>
      </div>
    </.form>
    """
  end

  attr :seconds, :integer, required: true

  # The draft in its loaded shape: the head with its badge, then a ledger of
  # rows, so nothing jumps when the map arrives. The seconds count up, so a
  # long wait never reads as stuck, motion or not; they are never announced.
  defp draft_loading(assigns) do
    assigns = assign(assigns, row_columns: @row_columns)

    ~H"""
    <section id="draft-loading" class="mt-10">
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div class="skeleton h-6 w-56 max-w-full" aria-hidden="true" />
        <.ai_badge id="draft-badge" status={:loading} label="Drafting" />
      </div>
      <p class="mt-1 text-sm text-ink-muted">
        <span id="draft-elapsed">
          Asking the coach, <.reading text={to_string(@seconds)} unit="s" class="text-ink" />.
        </span>
        Drafting takes up to a minute.
      </p>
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
              <div
                :for={col <- ["md:col-start-2", "md:col-start-3"]}
                class={[col, "md:row-start-1"]}
              >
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

  # The map's title and where it came from: the AI's draft, or no draft,
  # with why the AI gave none.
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
            label="No AI draft"
            reason={@result.reason && CoachText.reason(@result.reason)}
          />
        <% end %>
      </div>
      <p class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
        <%= if @result.status == :ai do %>
          Check each skill, the level to reach and the hours a beginner needs. The plan below follows every change.
        <% else %>
          Draft again, or add the skills yourself.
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
  # phones the level and hours take a second line. Each control has one
  # label. Errors run under the whole row, in words that say what to fix,
  # and the field points at them. A value of the wrong shape (a crafted
  # param) renders as empty.
  defp pack_row(assigns) do
    %{form: form, names: names} = assigns
    id = "pack-skill-#{form.index}"
    requires = ids(form[:requires].value)
    name = text(form[:name].value)
    level = text(form[:level].value)

    assigns =
      assign(assigns,
        id: id,
        name: name,
        level: level,
        hours: text(form[:hours].value),
        row_id: text(form[:id].value),
        origin: text(form[:origin].value),
        requires: requires,
        builds_on: requires |> Enum.map(&names[&1]) |> Enum.reject(&blank?/1),
        name_errors: shown_errors(form[:name]),
        level_errors: shown_errors(form[:level]),
        hours_errors: shown_errors(form[:hours]),
        hours_hint: hours_hint(level),
        levels: for(l <- 1..4, do: {Format.level_name(l), l}),
        row_columns: @row_columns
      )

    # every message with the id its field points at, name first
    row_errors =
      for {field, errors} <- [
            name: assigns.name_errors,
            level: assigns.level_errors,
            hours: assigns.hours_errors
          ],
          {msg, i} <- Enum.with_index(errors),
          do: {msg, CoreComponents.error_id("#{id}-#{field}", i)}

    assigns = assign(assigns, row_errors: row_errors)

    ~H"""
    <li
      id={@id}
      class={[
        "grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-3 gap-y-2 px-4 py-3 sm:px-5",
        @row_columns
      ]}
    >
      <input type="hidden" name="pack[skills_sort][]" value={@form.index} />
      <input type="hidden" name={@form[:id].name} value={@row_id} />
      <input type="hidden" name={@form[:origin].name} value={@origin} />
      <input :for={id <- @requires} type="hidden" name={@form[:requires].name <> "[]"} value={id} />

      <div class="col-start-1 row-start-1 min-w-0">
        <label for={"#{@id}-name"} class="sr-only">Skill name</label>
        <input
          type="text"
          id={"#{@id}-name"}
          name={@form[:name].name}
          value={@name}
          placeholder="Skill name"
          maxlength="60"
          autocomplete="off"
          phx-debounce="300"
          aria-invalid={@name_errors != [] && "true"}
          aria-describedby={described_by("#{@id}-name", @name_errors)}
          class={CoreComponents.control_class()}
        />
        <p
          :if={@builds_on != []}
          id={"#{@id}-requires"}
          class="mt-1.5 text-sm text-ink-muted text-pretty wrap-break-word"
        >
          Builds on {PlanText.join(@builds_on)}
        </p>
      </div>

      <div class="col-span-2 row-start-2 grid grid-cols-2 gap-3 md:contents">
        <div class="min-w-0 md:col-start-2 md:row-start-1">
          <label for={"#{@id}-level"} class="mb-1 block text-xs text-ink-muted md:sr-only">
            Level
          </label>
          <span class="relative block">
            <select
              id={"#{@id}-level"}
              name={@form[:level].name}
              aria-invalid={@level_errors != [] && "true"}
              aria-describedby={described_by("#{@id}-level", @level_errors)}
              class={[CoreComponents.control_class(), "peer appearance-none pr-9"]}
            >
              {Phoenix.HTML.Form.options_for_select(@levels, @level)}
            </select>
            <.icon
              name="hero-chevron-down-mini"
              class="pointer-events-none absolute inset-y-0 right-3 my-auto size-4 text-ink-muted"
            />
          </span>
        </div>
        <div class="min-w-0 md:col-start-3 md:row-start-1">
          <label for={"#{@id}-hours"} class="mb-1 block text-xs text-ink-muted md:sr-only">
            Hours
          </label>
          <input
            type="number"
            id={"#{@id}-hours"}
            name={@form[:hours].name}
            value={@hours}
            placeholder={@hours_hint}
            min="1"
            step="1"
            inputmode="numeric"
            phx-debounce="300"
            aria-invalid={@hours_errors != [] && "true"}
            aria-describedby={described_by("#{@id}-hours", @hours_errors)}
            class={CoreComponents.control_class()}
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

      <div :if={@row_errors != []} class="col-span-full">
        <.error :for={{msg, error_id} <- @row_errors} id={error_id}>{msg}</.error>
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

  defp described_by(_id, []), do: nil

  defp described_by(id, errors),
    do:
      errors
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {_, i} -> CoreComponents.error_id(id, i) end)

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

  # A form value as text, or nil when a crafted param gave it another shape.
  defp text(value) when is_binary(value) or is_integer(value), do: to_string(value)
  defp text(value) when is_atom(value) and value not in [nil, true, false], do: to_string(value)
  defp text(_value), do: nil

  # The row ids a row builds on: a list of strings, else none.
  defp ids(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp ids(_value), do: []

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

  attr :preview, :map, required: true
  attr :pace, :atom, default: nil
  attr :today, Date, required: true
  attr :stale?, :boolean, required: true

  # Below sm, the plan's figures pinned above the tab bar while the editor
  # scrolls, so a change shows its effect without scrolling down; it sits
  # in place once the editor ends. From sm the figures are in view anyway.
  defp summary_bar(assigns) do
    assigns =
      assign(assigns,
        total_minutes: assigns.preview.outcome.plan.total_minutes,
        finish_on: finish_on(assigns.preview, assigns.pace)
      )

    ~H"""
    <div
      id="pack-summary-bar"
      class={[
        "sticky bottom-[calc(4.25rem+env(safe-area-inset-bottom))] z-30 mt-6 sm:hidden",
        "flex items-center justify-between gap-3 rounded-card border border-line bg-surface px-4 py-2.5 shadow-float"
      ]}
    >
      <p class={["min-w-0 text-sm text-ink", @stale? && "opacity-90"]}>
        <.reading minutes={@total_minutes} />
        of study<span :if={@finish_on}>, finish <.reading text={Format.date(@finish_on, @today)} /></span>
      </p>
      <.text_link id="see-pack-plan" href="#pack-preview" class="shrink-0 text-sm">
        See the plan
      </.text_link>
    </div>
    """
  end

  attr :preview, :map, default: nil, doc: "`%{outcome, layout}`: the last valid map's plan"
  attr :pace, :atom, default: nil
  attr :today, Date, required: true
  attr :stale?, :boolean, default: false

  attr :stale_note, :atom,
    default: nil,
    doc: "`:fix` or `:new_skill`, what a stale preview waits on"

  # The map planned on the learner's week: the figures, the graph, then the
  # steps in the order the plan takes them, each with its estimate. Until
  # the map is first valid it says what it needs; a stale one stays, dimmed.
  defp pack_preview(%{preview: nil} = assigns) do
    ~H"""
    <section id="pack-preview" aria-labelledby="pack-preview-title" class="mt-12">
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
    %{outcome: %{plan: plan}, layout: layout} = assigns.preview

    assigns =
      assign(assigns,
        steps: plan.steps,
        total_minutes: plan.total_minutes,
        finish_on: finish_on(assigns.preview, assigns.pace),
        layout: layout
      )

    ~H"""
    <section id="pack-preview" aria-labelledby="pack-preview-title" class="mt-12">
      <h2 id="pack-preview-title" class="text-lg text-ink">On your week</h2>
      <p
        :if={@stale?}
        id="pack-preview-stale"
        class="mt-1 flex items-center gap-1.5 text-sm text-ink-muted"
      >
        <.icon name="hero-pause-circle-mini" class="size-4 shrink-0 text-ink-faint" />
        <%= if @stale_note == :fix do %>
          Fix what's marked above to update the plan.
        <% else %>
          Waiting on the new skill: the plan updates once it has a name and hours.
        <% end %>
      </p>
      <div
        data-stale={to_string(@stale?)}
        class={[
          "transition-opacity duration-(--motion-fast) ease-out-soft",
          @stale? && "opacity-90"
        ]}
      >
        <dl class="mt-3 grid grid-cols-2 border-y border-line sm:grid-cols-[1fr_1fr_1.25fr]">
          <.stat id="pack-skill-count" label="Skills" class="py-4 pr-4 sm:pr-6">
            <.reading text={to_string(length(@steps))} />
          </.stat>
          <.stat id="pack-total" label="Study time" class="border-l border-line py-4 pl-4 sm:px-6">
            <.reading minutes={@total_minutes} />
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

        <.graph_figure
          :if={@layout.edges != []}
          id="pack-graph"
          hint_id="pack-graph-hint"
          layout={@layout}
          label="This skill map as a graph"
          class="mt-3"
        />

        <h3 class="mt-8 text-base font-medium text-ink">In this order</h3>
        <ol id="pack-steps" class="mt-2 divide-y divide-line border-y border-line">
          <li
            :for={step <- @steps}
            id={"pack-step-#{step.key}"}
            class="flex items-baseline gap-3 py-2.5 text-sm text-ink"
          >
            <span class="w-6 shrink-0 text-right text-ink-muted tabular-nums">{step.position}</span>
            <span class="min-w-0 flex-1 wrap-break-word">{step.name}</span>
            <.reading minutes={step.minutes} class="shrink-0" />
          </li>
        </ol>
      </div>
    </section>
    """
  end

  attr :adoptable?, :boolean, required: true
  attr :stale_note, :atom, default: nil, doc: "`:fix` or `:new_skill`, what the map waits on"
  attr :goal_title, :string, default: nil, doc: "the goal the map replaces"
  attr :error, :string, default: nil

  # The screen's one primary once a map exists. Until the plan above is the
  # map's own it is quiet and disabled, with what it waits on beside it;
  # then the line says what saving does, and which goal it replaces.
  defp adopt_row(assigns) do
    ~H"""
    <div id="adopt" class="mt-8">
      <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:gap-4">
        <.button
          id="adopt-pack"
          variant={if @adoptable?, do: "primary", else: "secondary"}
          disabled={!@adoptable?}
          phx-click="adopt_pack"
          aria-describedby="adopt-hint"
          class="w-full shrink-0 sm:w-auto"
        >
          Make it my goal
        </.button>
        <p id="adopt-hint" class="text-sm text-ink-muted text-pretty wrap-break-word">
          <%= cond do %>
            <% !@adoptable? and @stale_note == :fix -> %>
              Fix what's marked above first.
            <% !@adoptable? -> %>
              Give every skill a name and hours first.
            <% @goal_title -> %>
              Replaces your current goal, <span class="font-medium text-ink">{@goal_title}</span>,
              and plans your path from these skills.
            <% true -> %>
              Saves these skills as your goal and plans your path from them.
          <% end %>
        </p>
      </div>
      <div :if={@error} id="adopt-error" role="alert">
        <.error>{@error}</.error>
      </div>
    </div>
    """
  end

  # The finish date at the profile's pace, or nil with no study time.
  defp finish_on(%{outcome: %{paces: paces}}, pace) when not is_nil(pace) do
    case PlanText.schedule_at(paces, pace) do
      nil -> nil
      schedule -> schedule.finish_on
    end
  end

  defp finish_on(_preview, nil), do: nil

  attr :topic, :string, required: true
  attr :edited?, :boolean, required: true

  # Drafting again replaces the map, edits and all, and costs another call,
  # so it asks first. "Keep this map" comes first, so the sheet focuses it.
  defp redraft_sheet(assigns) do
    ~H"""
    <.sheet id="confirm-redraft" show on_cancel={JS.push("keep_map")}>
      <:title>{if @edited?, do: "Replace your edited map?", else: "Replace this map?"}</:title>
      <p class="text-ink-muted text-pretty wrap-break-word">
        The coach drafts a new map for {@topic} in place of this one, which takes up to a minute.
        <span :if={@edited?}>Your changes to this one are lost.</span>
      </p>
      <:actions>
        <.button id="keep-map" phx-click={JS.exec("data-cancel", to: "#confirm-redraft")}>
          Keep this map
        </.button>
        <.button id="confirm-redraft-button" variant="danger" phx-click="confirm_redraft">
          Draft again
        </.button>
      </:actions>
    </.sheet>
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
