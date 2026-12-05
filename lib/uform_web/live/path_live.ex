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
  """
  use UformWeb, :live_view

  import UformWeb.PathComponents

  alias Uform.Paths
  alias Uform.Paths.{PathStep, Progress}
  alias Uform.Planning.{Estimator, Schedule}
  alias Uform.Profiles
  alias UformWeb.{PlanText, PlanUpdates}

  @paces %{"sprint" => :sprint, "steady" => :steady, "gentle" => :gentle}

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Path", status: :loading)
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

  # The experience line, said once for the list: years of experience scale
  # every estimate by the same factor.
  defp experience_factor(planned) do
    case planned do
      [%PathStep{experience_factor: factor} | _] when factor != 1.0 -> factor
      _none -> nil
    end
  end

  defp next_step_id(%Progress{next_step: nil}), do: nil
  defp next_step_id(%Progress{next_step: step}), do: step.id

  ## Text

  defp steps_word(1), do: "step"
  defp steps_word(_count), do: "steps"

  # "11 steps, 118.5 h, version 1": the summary's plain copy for assistive tech.
  defp summary(%Progress{step_count: count, remaining_minutes: minutes, path: path}),
    do: "#{count} #{steps_word(count)}, #{Format.duration(minutes)}, version #{path.version}"

  defp pace_detail({:ok, %Schedule{finish_on: finish_on}}, today),
    do: Format.date(finish_on, today)

  defp pace_detail({:error, :no_study_time}, _today), do: "no time"

  # The Skipped group's lede, true for the steps it holds: the learner's own
  # skips (which Restore can undo) and the planner's, which come to under
  # its threshold, with or without a transfer.
  defp skipped_lede(skipped) do
    below = Format.duration(Estimator.skip_below_minutes())

    case Enum.split_with(skipped, &PathStep.settled?/1) do
      {_yours, []} -> "You skipped these. Restore one to plan it again."
      {[], _planners} -> "Each comes to under #{below} of study, so uform leaves it out."
      _both -> "You skipped some; the rest come to under #{below} of study."
    end
  end

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:path}>
      <.header>
        {if @status == :ready, do: @goal_title, else: "Your path"}
        <:subtitle :if={@status == :ready}>
          <span id="path-summary"><span class="sr-only select-none">{summary(@progress)}</span><span
            aria-hidden="true"
            phx-no-format
          ><.reading text={to_string(@progress.step_count)} sr={false} /> {steps_word(@progress.step_count)}, <.reading minutes={@progress.remaining_minutes} sr={false} />, version <.reading text={to_string(@progress.path.version)} sr={false} /></span></span>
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
          <div class="space-y-10">
            <.plan_fit progress={@progress} deadline={@deadline} today={@today} />
            <.steps planned={@planned} progress={@progress} names={@names} origins={@origins} />
            <.skipped :if={@skipped != []} skipped={@skipped} names={@names} origins={@origins} />
          </div>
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
          <.segmented id="pace" label="Pace" event="set_pace" selected={@progress.selected}>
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

  defp steps(assigns) do
    assigns =
      assign(assigns,
        next_step_id: next_step_id(assigns.progress),
        experience: experience_factor(assigns.planned)
      )

    ~H"""
    <section aria-labelledby="steps-title">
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
          <li :for={{step, number} <- Enum.with_index(@planned, 1)}>
            <.path_step
              id={"step-#{step.id}"}
              step={step}
              names={@names}
              state={step_state(step, @next_step_id)}
              remaining={@progress.step_remaining[step.id]}
              position={number}
              origin={@origins[step.skill_key]}
              fold={step_state(step, @next_step_id) != :current}
              frame={false}
              class={[
                "px-4 py-3.5 sm:px-5",
                step_state(step, @next_step_id) == :current && "bg-sun-soft"
              ]}
            >
              <:actions :if={step.status == :pending}>
                <.button
                  id={"skip-#{step.id}"}
                  variant="ghost"
                  size="sm"
                  phx-click="skip_step"
                  phx-value-id={step.id}
                  aria-label={"Skip, I know it: #{step.name}"}
                  class="-mr-4 sm:-mr-3"
                >
                  Skip, I know it
                </.button>
              </:actions>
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
      <p class="mt-0.5 text-sm text-ink-muted">{skipped_lede(@skipped)}</p>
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

  # The pace panel's and the steps' shape while the socket connects.
  defp path_skeleton(assigns) do
    ~H"""
    <div id="path-loading" role="status" aria-label="Loading your path" aria-busy="true">
      <div class="skeleton h-5 w-40" />
      <div class="skeleton mt-2 h-3.5 w-80 max-w-full" />
      <div class="mt-3 rounded-card border border-line bg-surface p-4 sm:p-5">
        <div class="grid grid-cols-3 gap-1">
          <div :for={_ <- 1..3} class="skeleton h-12" />
        </div>
        <div class="skeleton mt-6 h-4 w-64 max-w-full" />
        <div class="skeleton mt-3 h-2 w-full" />
      </div>
      <div class="skeleton mt-10 h-5 w-24" />
      <div class="mt-3 divide-y divide-line rounded-card border border-line bg-surface">
        <div :for={_ <- 1..4} class="flex gap-3 px-4 py-4 sm:gap-6 sm:px-5">
          <div class="skeleton size-7 shrink-0" />
          <div class="min-w-0 flex-1">
            <div class="skeleton h-5 w-40 max-w-full" />
            <div class="skeleton mt-2.5 h-3.5 w-28" />
          </div>
          <div class="w-16 sm:w-28">
            <div class="skeleton ml-auto h-4 w-14" />
            <div class="skeleton mt-3 h-2 w-full" />
          </div>
        </div>
      </div>
    </div>
    """
  end
end
