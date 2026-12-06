defmodule UformWeb.PathLive do
  @moduledoc """
  The learning path (C3): the steps in order (prerequisites first), with
  their estimates and the time known skills save; the finish date at each
  pace; whether the selected pace meets the deadline; and one-click fixes
  when it doesn't.

  Everything comes from `Uform.Paths.progress/2`, recomputed from `@today`.
  Switching the pace or moving the deadline saves the profile only: the
  schedule is derived on read, so no new path version is made. Dropping the
  optional skills changes the plan's inputs, so that handler excludes them
  and replans once with `Uform.Paths.generate/2`. Skipping a step, and
  restoring one the learner skipped, record progress on the active version.
  PubSub messages only re-read.

  Skipping moves a row into the Skipped group, so focus moves to the next
  row's Skip (or, after the last one, to the skipped step's Restore), and
  restoring moves it to the restored row's Skip: the `"focus"` event, which
  `app.js` handles once the page is patched.

  Each pending row has a "Show coach notes" toggle. Opening a step with no
  notes yet asks the coach once (`start_async`, keyed by the step); a stored
  answer shows without a call, and closing and reopening a row, or a reload
  mid-call, asks nothing more. `@notes` maps a step id to its
  `Uform.Coach.Result` (or `:loading`) and `@open_notes` is the set of open
  rows. Ids from the page are checked against the loaded path's pending
  steps; anything else changes nothing.

  Export, under the pace (beside the steps from lg, after them on phones),
  downloads the plan from the same derived schedule
  (`UformWeb.ExportController`): a calendar, one event per study day from
  the time the learner picks (`@export_form`'s `"at"`, checked by
  `UformWeb.Exports.Ics.time/1`), and a Markdown checklist. Both
  are `download` links carrying the local `today`, which LiveView leaves
  alone: a native form submit would unload the socket, and a download never
  replaces the page. The time's form only patches the calendar link.
  """
  use UformWeb, :live_view

  import UformWeb.PathComponents

  alias Uform.Coach
  alias Uform.Paths
  alias Uform.Paths.{PathStep, Progress}
  alias Uform.Planning.Schedule
  alias Uform.Profiles
  alias UformWeb.{CoachCalls, PlanText, PlanUpdates, UformComponents}
  alias UformWeb.Exports.Ics

  @paces %{"sprint" => :sprint, "steady" => :steady, "gentle" => :gentle}

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Path",
        status: :loading,
        notes: %{},
        open_notes: MapSet.new(),
        export_form: export_form(nil)
      )

    {:ok, if(connected?(socket), do: socket |> PlanUpdates.subscribe() |> load(), else: socket)}
  end

  ## Events

  @impl true
  def handle_event("set_pace", %{"option" => pace}, socket) when is_map_key(@paces, pace) do
    done = "Switched to #{Format.pace(Map.fetch!(@paces, pace))}."
    {:noreply, save_profile(socket, %{"pace" => pace}, done)}
  end

  def handle_event("set_pace", _params, socket),
    do: {:noreply, put_flash(socket, :error, "Pick Sprint, Steady or Gentle.")}

  def handle_event("extend_deadline", _params, socket) do
    case find_suggestion(socket.assigns, :extend_deadline) do
      {:extend_deadline, date} ->
        done = "Moved the deadline to #{Format.date(date, socket.assigns.today)}."
        {:noreply, save_profile(socket, %{"deadline" => Date.to_iso8601(date)}, done)}

      nil ->
        {:noreply, put_flash(socket, :error, "That fix no longer applies.")}
    end
  end

  def handle_event("drop_recommended", _params, socket) do
    with {:drop_recommended, _minutes, _finish_on} <-
           find_suggestion(socket.assigns, :drop_recommended),
         [_ | _] = keys <- optional_keys(socket.assigns.progress) do
      {:noreply, drop(socket, keys)}
    else
      _no_fix -> {:noreply, put_flash(socket, :error, "That fix no longer applies.")}
    end
  end

  def handle_event("skip_step", %{"id" => id}, socket) when is_binary(id) do
    case Paths.skip_step(socket.assigns.current_scope, id) do
      {:ok, step} ->
        socket = load(socket)

        {:noreply,
         socket
         |> put_flash(:info, "Skipped #{step.name}. Restore it under Skipped.")
         |> push_event("focus", %{to: after_skip(socket.assigns, step)})}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "That step can't be skipped.")}
    end
  end

  # Malformed params (no step id) change nothing; the flash says so.
  def handle_event("skip_step", _params, socket),
    do: {:noreply, put_flash(socket, :error, "That step can't be skipped.")}

  def handle_event("restore_step", %{"id" => id}, socket) when is_binary(id) do
    case Paths.reopen_step(socket.assigns.current_scope, id) do
      {:ok, step} ->
        {:noreply,
         socket
         |> load()
         |> put_flash(:info, "Restored #{step.name}.")
         |> push_event("focus", %{to: "#skip-#{step.id}"})}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "That step can't be restored.")}
    end
  end

  def handle_event("restore_step", _params, socket),
    do: {:noreply, put_flash(socket, :error, "That step can't be restored.")}

  def handle_event("toggle_notes", %{"id" => id}, socket) when is_binary(id) do
    case pending_step(socket.assigns, id) do
      %PathStep{} = step -> {:noreply, toggle_notes(socket, step)}
      nil -> {:noreply, socket}
    end
  end

  def handle_event("toggle_notes", _params, socket), do: {:noreply, socket}

  # Asks again for an open row, unless it is already asking.
  def handle_event("refresh_notes", %{"id" => id}, socket) when is_binary(id) do
    open? = MapSet.member?(socket.assigns.open_notes, id)

    case {open?, pending_step(socket.assigns, id)} do
      {true, %PathStep{}} ->
        if CoachCalls.asking?(socket, :notes, id),
          do: {:noreply, socket},
          else: {:noreply, start_notes(socket, id)}

      _unknown ->
        {:noreply, socket}
    end
  end

  def handle_event("refresh_notes", _params, socket), do: {:noreply, socket}

  # The calendar's first-session time, checked against the offered times.
  def handle_event("set_export_at", %{"at" => at}, socket),
    do: {:noreply, assign(socket, :export_form, export_form(at))}

  def handle_event("set_export_at", _params, socket), do: {:noreply, socket}

  # A step replanned away shows nothing; a crashed task (a coach bug) still
  # shows the standard notes.
  @impl true
  def handle_async({:notes, id}, async_result, socket) do
    scope = socket.assigns.current_scope
    on_exit = fn -> Coach.transfer_notes_fallback(scope, id, :unavailable) end
    {:noreply, CoachCalls.settle(socket, :notes, id, async_result, on_exit)}
  end

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.progress(scope, today) do
      {:ok, progress} -> assign_progress(socket, progress)
      {:error, missing} -> assign(socket, status: missing)
    end
  end

  defp assign_progress(socket, progress) do
    scope = socket.assigns.current_scope
    profile = Profiles.get_profile(scope)
    graph = Profiles.graph(scope)
    {skipped, planned} = Enum.split_with(progress.path.steps, &(&1.status == :skipped))

    assign(socket,
      status: :ready,
      progress: progress,
      goal_title: (profile.active_goal && profile.active_goal.title) || "Your path",
      deadline: profile.deadline,
      names: PlanText.names(graph),
      origins: PlanText.origins(graph),
      planned: planned,
      skipped: skipped
    )
  end

  ## Coach notes

  # A pending step of the loaded path, or nil: the only ids notes are asked for.
  defp pending_step(%{status: :ready, progress: %Progress{path: path}}, id),
    do: Enum.find(path.steps, &(&1.id == id and &1.status == :pending))

  defp pending_step(_assigns, _id), do: nil

  defp toggle_notes(socket, %PathStep{id: id} = step) do
    %{open_notes: open, notes: notes} = socket.assigns

    cond do
      MapSet.member?(open, id) ->
        assign(socket, open_notes: MapSet.delete(open, id))

      is_map_key(notes, id) ->
        assign(socket, open_notes: MapSet.put(open, id))

      cached = Coach.cached_notes(step) ->
        assign(socket, open_notes: MapSet.put(open, id), notes: Map.put(notes, id, cached))

      true ->
        socket |> assign(open_notes: MapSet.put(open, id)) |> start_notes(id)
    end
  end

  defp start_notes(socket, id) do
    scope = socket.assigns.current_scope
    CoachCalls.ask(socket, :notes, id, fn -> Coach.transfer_notes(scope, id) end)
  end

  ## Changing the profile and the plan

  defp save_profile(socket, attrs, done) do
    case Profiles.save_profile(socket.assigns.current_scope, attrs) do
      {:ok, _profile} -> socket |> load() |> put_flash(:info, done)
      {:error, _changeset} -> put_flash(socket, :error, "Couldn't save your change. Try again.")
    end
  end

  # Excludes every optional skill still pending in one transaction, then
  # replans once, because the plan's inputs changed. When the exclusion
  # fails nothing changed, so nothing is replanned.
  defp drop(socket, keys) do
    %{current_scope: scope, today: today, progress: progress} = socket.assigns

    with {:ok, _goal_skills} <- Profiles.exclude_goal_skills(scope, keys),
         {:ok, path} <- replan(scope, today) do
      done =
        PlanText.replanned("Dropped the optional skills", progress.path.version, path.version)

      socket |> load() |> put_flash(:info, done)
    else
      {:error, :replan_failed} ->
        socket
        |> load()
        |> put_flash(
          :error,
          "Dropped the optional skills, but the path couldn't be updated. Try again."
        )

      {:error, _reason} ->
        put_flash(socket, :error, "Couldn't drop the optional skills. Nothing was replanned.")
    end
  end

  defp replan(scope, today) do
    case Paths.generate(scope, today) do
      {:ok, path} -> {:ok, path}
      {:error, _reason} -> {:error, :replan_failed}
    end
  end

  ## Derivations

  # The selected pace's fixes; empty when it meets the deadline (or has none).
  defp suggestions(%Progress{} = progress) do
    case PlanText.selected_schedule(progress) do
      %Schedule{fits_deadline: false, suggestions: suggestions} -> suggestions
      _other -> []
    end
  end

  defp find_suggestion(%{status: :ready, progress: progress}, kind),
    do: Enum.find(suggestions(progress), &(elem(&1, 0) == kind))

  defp find_suggestion(_assigns, _kind), do: nil

  defp optional_keys(%Progress{path: path}) do
    path.steps
    |> Enum.filter(&(&1.status == :pending and &1.importance == :recommended))
    |> Enum.map(& &1.skill_key)
    |> Enum.uniq()
  end

  # Where focus goes once `step` is skipped: the next pending row's Skip, or
  # the skipped step's own Restore when it was the last.
  defp after_skip(%{status: :ready, planned: planned}, step) do
    case Enum.find(planned, &(&1.status == :pending and &1.position > step.position)) do
      nil -> "#restore-#{step.id}"
      next -> "#skip-#{next.id}"
    end
  end

  defp after_skip(_assigns, step), do: "#restore-#{step.id}"

  defp next_step_id(%Progress{next_step: nil}), do: nil
  defp next_step_id(%Progress{next_step: step}), do: step.id

  ## Text

  # "11 steps, 118.5 h, version 1": the summary's plain copy for assistive tech.
  # The head's line, so the finish date shows at the top on phones too,
  # where the pace (and its dates) follows the steps: "10 steps, 109.3 h,
  # version 2, finishing Fri 7 May 2027" (no date without study time).
  defp summary(
         %Progress{step_count: count, remaining_minutes: minutes, path: path} = progress,
         today
       ) do
    finish =
      case PlanText.finish_on(progress) do
        nil -> ""
        finish_on -> ", finishing #{Format.date(finish_on, today)}"
      end

    "#{Format.count(count, "step")}, #{Format.duration(minutes)}, version #{path.version}#{finish}"
  end

  defp pace_detail({:ok, %Schedule{finish_on: finish_on}}, today),
    do: Format.date(finish_on, today)

  defp pace_detail({:error, :no_study_time}, _today), do: "no time"

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={:path}>
      <.header>
        {if @status == :ready, do: @goal_title, else: "Your path"}
        <:subtitle :if={@status == :ready}>
          <span id="path-summary"><span class="sr-only select-none">{summary(@progress, @today)}</span><span
            aria-hidden="true"
            phx-no-format
          ><.reading text={to_string(@progress.step_count)} sr={false} /> {Format.noun(@progress.step_count, "step")}, <.reading minutes={@progress.remaining_minutes} sr={false} />, version <.reading text={to_string(@progress.path.version)} sr={false} /><%= if finish_on = PlanText.finish_on(@progress) do %>, finishing <.reading text={Format.date(finish_on, @today)} sr={false} /><% end %></span></span>
        </:subtitle>
        <:subtitle :if={@status == :loading}>
          <span class="skeleton inline-block h-4 w-48 align-middle" aria-hidden="true" />
        </:subtitle>
      </.header>

      <%= case @status do %>
        <% :loading -> %>
          <.path_skeleton />
        <% :no_profile -> %>
          <.setup_needed status={:no_profile} />
        <% :no_goal -> %>
          <.setup_needed status={:no_goal} />
        <% :no_path -> %>
          <.setup_needed status={:no_path} />
        <% :ready -> %>
          <%!-- the steps lead; from lg the pace and the export sit beside them --%>
          <Layouts.split id="path-split">
            <:main>
              <.steps
                planned={@planned}
                progress={@progress}
                names={@names}
                origins={@origins}
                notes={@notes}
                open_notes={@open_notes}
              />
              <.skipped :if={@skipped != []} skipped={@skipped} names={@names} origins={@origins} />
            </:main>
            <:aside>
              <.plan_fit progress={@progress} deadline={@deadline} today={@today} />
              <.export progress={@progress} today={@today} form={@export_form} />
            </:aside>
          </Layouts.split>
      <% end %>
    </Layouts.app>
    """
  end

  # The pace switcher and the budget meter as one panel, with the fixes in
  # its last zone when the selected pace runs past the deadline.
  attr :progress, Progress, required: true
  attr :deadline, Date, default: nil
  attr :today, Date, required: true

  defp plan_fit(assigns) do
    assigns = assign(assigns, :suggestions, suggestions(assigns.progress))

    ~H"""
    <section id="plan-fit" aria-labelledby="plan-fit-title">
      <h2 id="plan-fit-title" class="text-lg text-ink">Pace and deadline</h2>
      <p class="mt-0.5 text-sm text-ink-muted">
        Each pace finishes on a different date. Switching keeps your steps.
      </p>
      <.panel class="mt-3">
        <div class="p-4 sm:p-5">
          <%!-- in the side column (lg) the paces stack as rows, the date at
               the right, as they do on phones --%>
          <.segmented
            id="pace"
            label="Pace"
            event="set_pace"
            selected={@progress.selected}
            class="lg:grid-flow-row lg:[&>button]:flex-row lg:[&>button]:justify-between lg:[&>button]:gap-3 lg:[&>button]:px-3"
          >
            <:option
              :for={pace <- [:sprint, :steady, :gentle]}
              value={pace}
              detail={pace_detail(@progress.paces[pace], @today)}
            >
              {Format.pace(pace)}
            </:option>
          </.segmented>
          <.budget_meter
            id="budget"
            today={@today}
            finish_on={PlanText.finish_on(@progress)}
            deadline={@deadline}
            remaining_minutes={@progress.remaining_minutes}
            class="mt-6"
          />
        </div>
        <div
          :if={@suggestions != []}
          id="suggestions"
          class="scroll-mt-20 border-t border-line p-4 sm:p-5"
        >
          <h3 class="text-base text-ink">Finish by your deadline</h3>
          <p class="mt-0.5 text-sm text-ink-muted">
            {Format.pace(@progress.selected)} pace runs past it. Try one of these changes.
          </p>
          <div class="mt-3 flex flex-wrap gap-2">
            <.suggestion :for={suggestion <- @suggestions} suggestion={suggestion} today={@today} />
          </div>
        </div>
      </.panel>
    </section>
    """
  end

  attr :suggestion, :any, required: true, doc: "a `Uform.Planning.Schedule` suggestion"
  attr :today, Date, required: true

  defp suggestion(%{suggestion: {:switch_pace, pace, finish_on}} = assigns) do
    assigns = assign(assigns, pace: pace, finish_on: finish_on)

    ~H"""
    <.button id={"suggest-pace-#{@pace}"} size="sm" phx-click="set_pace" phx-value-option={@pace}>
      Switch to {Format.pace(@pace)}, finish {Format.date(@finish_on, @today)}
    </.button>
    """
  end

  defp suggestion(%{suggestion: {:drop_recommended, minutes, _finish_on}} = assigns) do
    assigns = assign(assigns, :minutes, minutes)

    ~H"""
    <.button id="suggest-drop" size="sm" phx-click="drop_recommended">
      Drop the optional skills, save {Format.duration(@minutes)}
    </.button>
    """
  end

  defp suggestion(%{suggestion: {:extend_deadline, date}} = assigns) do
    assigns = assign(assigns, :date, date)

    ~H"""
    <.button id="suggest-deadline" size="sm" phx-click="extend_deadline">
      Move the deadline to {Format.date(@date, @today)}
    </.button>
    """
  end

  # The path as a record: every planned step a row of one surface, in path
  # order, its hours in the right-hand column; the current row on the tint.
  attr :planned, :list, required: true, doc: "the done and pending steps, in order"
  attr :progress, Progress, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true
  attr :notes, :map, required: true, doc: "step id to its coach `Result`, or `:loading`"
  attr :open_notes, :any, required: true, doc: "the ids of the rows with their notes open"

  defp steps(assigns) do
    next_step_id = next_step_id(assigns.progress)

    # each row's number and card state, worked out once
    rows =
      for {step, number} <- Enum.with_index(assigns.planned, 1),
          do: {step, number, step_state(step, next_step_id)}

    # the bars share one scale, the longest pending step, so they read as relative size
    scale =
      UformComponents.bar_scale(
        for %PathStep{status: :pending} = s <- assigns.planned,
            do: {s.est_minutes, s.base_minutes, s.discount}
      )

    assigns =
      assign(assigns,
        rows: rows,
        scale: scale,
        experience: PlanText.experience_factor(assigns.planned)
      )

    ~H"""
    <section id="steps-section" aria-labelledby="steps-title">
      <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h2 id="steps-title" class="text-lg text-ink">Steps</h2>
        <p class="text-sm text-ink-muted">
          <.reading
            text={"#{@progress.done_count} of #{@progress.step_count}"}
            class="text-ink"
          /> done
        </p>
      </div>
      <p :if={@experience} id="steps-experience" class="mt-0.5 text-sm text-ink-muted">
        Estimates include <.experience_note factor={@experience} />.
      </p>
      <.panel class="mt-3 overflow-hidden">
        <ol id="steps" class="divide-y divide-line">
          <li :for={{step, number, state} <- @rows}>
            <.path_step
              id={"step-#{step.id}"}
              step={step}
              names={@names}
              state={state}
              remaining={@progress.step_remaining[step.id]}
              position={number}
              origin={@origins[step.skill_key]}
              fold={state != :current}
              frame={false}
              scale_minutes={@scale}
              class={["px-4 py-3.5 sm:px-5", state == :current && "bg-sun-soft"]}
            >
              <:extras :if={step.status == :pending}>
                <.disclosure
                  id={"notes-toggle-#{step.id}"}
                  expanded={MapSet.member?(@open_notes, step.id)}
                  phx-click="toggle_notes"
                  phx-value-id={step.id}
                  aria-controls={"notes-#{step.id}"}
                >
                  {gettext("Coach notes")}<span class="sr-only">: {step.name}</span>
                </.disclosure>
              </:extras>
              <:actions :if={step.status == :pending}>
                <.button
                  id={"skip-#{step.id}"}
                  variant="ghost"
                  size="sm"
                  phx-click="skip_step"
                  phx-value-id={step.id}
                  aria-label={"Skip, I know it: #{step.name}"}
                  class="-ml-4 sm:-ml-3"
                >
                  Skip, I know it
                </.button>
              </:actions>
              <.coach_notes
                :if={step.status == :pending and MapSet.member?(@open_notes, step.id)}
                id={"notes-#{step.id}"}
                result={Map.get(@notes, step.id, :loading)}
                step_id={step.id}
                step_name={step.name}
                minutes={step.est_minutes}
                names={@names}
                class="-mx-4 mt-3 -mb-3.5 border-t border-line px-4 py-4 sm:-mx-5 sm:px-5"
              />
            </.path_step>
          </li>
        </ol>
        <p :if={@planned == []} class="px-4 py-5 text-sm text-ink-muted sm:px-5">
          Nothing left to study: every step is skipped.
        </p>
      </.panel>
    </section>
    """
  end

  # Skipped steps in their own group, each with its real reason; the ones
  # you skipped can be restored.
  attr :skipped, :list, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true

  defp skipped(assigns) do
    ~H"""
    <section id="skipped" aria-labelledby="skipped-title">
      <h2 id="skipped-title" class="text-lg text-ink">Skipped</h2>
      <p class="mt-0.5 text-sm text-ink-muted">{PlanText.skipped_lede(@skipped)}</p>
      <.panel class="mt-3">
        <ul class="divide-y divide-line">
          <li :for={step <- @skipped}>
            <.path_step
              id={"skipped-#{step.id}"}
              step={step}
              names={@names}
              state={:skipped}
              origin={@origins[step.skill_key]}
              frame={false}
              class="px-4 py-4 sm:px-5"
            >
              <:actions :if={PathStep.settled?(step)}>
                <.button
                  id={"restore-#{step.id}"}
                  size="sm"
                  phx-click="restore_step"
                  phx-value-id={step.id}
                  aria-label={"Restore: #{step.name}"}
                >
                  Restore
                </.button>
              </:actions>
            </.path_step>
          </li>
        </ul>
      </.panel>
    </section>
    """
  end

  # The plan as files, from the same derived schedule: two rows of one
  # surface, each a name, a reading and a download link of the same size.
  # The time select is a LiveView form (phx-submit too, so a submit never
  # goes native and unloads the socket) that only patches the calendar link.
  attr :progress, Progress, required: true
  attr :today, Date, required: true
  attr :form, Phoenix.HTML.Form, required: true, doc: "the calendar's first-session time, `at`"

  defp export(assigns) do
    assigns =
      assign(assigns, iso_today: Date.to_iso8601(assigns.today), at: assigns.form[:at].value)

    ~H"""
    <section id="export" aria-labelledby="export-title">
      <h2 id="export-title" class="text-lg text-ink">Export</h2>
      <p class="mt-0.5 text-sm text-ink-muted">
        Both files follow the pace you picked. Export again after your path changes.
      </p>
      <.panel class="mt-3">
        <ul class="divide-y divide-line">
          <li class="grid gap-3 px-4 py-3.5 sm:grid-cols-[1fr_auto] sm:gap-x-6 sm:px-5 lg:grid-cols-1">
            <div class="min-w-0">
              <h3 class="text-lg text-ink">Calendar</h3>
              <p id="export-calendar-reading" class="mt-0.5 text-sm text-ink-muted">
                {PlanText.calendar_reading(@progress, @today)}
              </p>
              <.form
                for={@form}
                id="export-calendar"
                phx-change="set_export_at"
                phx-submit="set_export_at"
                class="mt-3 max-w-md [&>div]:mb-0 [&_.relative]:w-32"
              >
                <.input
                  field={@form[:at]}
                  type="select"
                  id="export-at"
                  label="First session at"
                  hint="On each study day, your local time. The day's sessions follow back to back."
                  options={Ics.times()}
                />
              </.form>
            </div>
            <.button
              id="export-ics"
              size="sm"
              href={~p"/path/export.ics?#{[at: @at, today: @iso_today]}"}
              download
              class="max-sm:w-full sm:min-w-52 sm:self-start lg:justify-self-start"
            >
              Download calendar (.ics)
            </.button>
          </li>
          <li class="grid gap-3 px-4 py-3.5 sm:grid-cols-[1fr_auto] sm:gap-x-6 sm:px-5 lg:grid-cols-1">
            <div class="min-w-0">
              <h3 class="text-lg text-ink">Checklist</h3>
              <p id="export-checklist-reading" class="mt-0.5 text-sm text-ink-muted">
                {PlanText.checklist_reading(@progress)}
              </p>
            </div>
            <.button
              id="export-markdown"
              size="sm"
              href={~p"/path/export.md?today=#{@iso_today}"}
              download
              class="max-sm:w-full sm:min-w-52 sm:self-start lg:justify-self-start"
            >
              Download checklist (.md)
            </.button>
          </li>
        </ul>
      </.panel>
    </section>
    """
  end

  # The export's time form, its `at` one of the offered times (params are
  # untrusted: anything else is the default).
  defp export_form(at), do: to_form(%{"at" => Ics.time(at)})

  # The steps' shape, and the pace panel's beside them, while the socket
  # connects.
  defp path_skeleton(assigns) do
    ~H"""
    <div id="path-loading" role="status" aria-label="Loading your path" aria-busy="true">
      <Layouts.split id="path-loading-split">
        <:main>
          <div>
            <div class="skeleton h-5 w-24" />
            <div class="mt-3 divide-y divide-line rounded-card border border-line bg-surface">
              <.skeleton_rows />
            </div>
          </div>
        </:main>
        <:aside>
          <div>
            <div class="skeleton h-5 w-40" />
            <div class="skeleton mt-2 h-3.5 w-80 max-w-full" />
            <div class="mt-3 rounded-card border border-line bg-surface p-4 sm:p-5">
              <div class="grid gap-1 sm:grid-cols-3 lg:grid-cols-1">
                <div :for={_ <- 1..3} class="skeleton h-12" />
              </div>
              <div class="skeleton mt-6 h-4 w-64 max-w-full" />
              <div class="skeleton mt-3 h-2 w-full" />
            </div>
          </div>
        </:aside>
      </Layouts.split>
    </div>
    """
  end
end
