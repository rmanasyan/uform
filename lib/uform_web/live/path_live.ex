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
  and replans once with `Uform.Paths.generate/2`. Skipping a step records
  progress on the active version. PubSub messages only re-read.
  """
  use UformWeb, :live_view

  import UformWeb.PathComponents

  alias Uform.Paths
  alias Uform.Paths.{PathStep, Progress}
  alias Uform.Planning.{Estimator, Schedule}
  alias Uform.Profiles
  alias UformWeb.PlanText

  @paces %{"sprint" => :sprint, "steady" => :steady, "gentle" => :gentle}

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Path", status: :loading)
    {:ok, if(connected?(socket), do: subscribe_and_load(socket), else: socket)}
  end

  defp subscribe_and_load(socket) do
    scope = socket.assigns.current_scope
    :ok = Profiles.subscribe(scope)
    :ok = Paths.subscribe(scope)
    load(socket)
  end

  ## Events

  @impl true
  def handle_event("set_pace", %{"value" => value}, socket) when is_map_key(@paces, value) do
    done = "Switched to #{Format.pace(Map.fetch!(@paces, value))}."
    {:noreply, save_profile(socket, %{"pace" => value}, done)}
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
      {:ok, step} -> {:noreply, socket |> load() |> put_flash(:info, "Skipped #{step.name}.")}
      {:error, :not_found} -> {:noreply, put_flash(socket, :error, "That step can't be skipped.")}
    end
  end

  # Malformed params (no step id) change nothing; the flash says so.
  def handle_event("skip_step", _params, socket),
    do: {:noreply, put_flash(socket, :error, "That step can't be skipped.")}

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.progress(scope, today) do
      {:ok, progress} -> assign_progress(socket, progress)
      {:error, :no_profile} -> assign(socket, status: :no_profile)
      {:error, :no_path} -> assign(socket, status: no_path_status(Profiles.get_profile(scope)))
    end
  end

  defp no_path_status(%{active_goal: nil}), do: :no_goal
  defp no_path_status(_profile), do: :no_path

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
      origins: Map.new(graph.skills, fn {key, skill} -> {key, skill.origin} end),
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
      done = replanned("Dropped the optional skills", progress.path.version, path.version)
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

  defp replanned(done, version, version), do: done <> "."
  defp replanned(done, _before, version), do: "#{done}. Path updated to version #{version}."

  ## Derivations

  # The selected pace's fixes; empty when it meets the deadline (or has none).
  defp suggestions(%Progress{paces: paces, selected: selected}) do
    case Map.fetch!(paces, selected) do
      {:ok, %Schedule{fits_deadline: false, suggestions: suggestions}} -> suggestions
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

  defp next_step_id(%Progress{next_step: nil}), do: nil
  defp next_step_id(%Progress{next_step: step}), do: step.id

  ## Text

  defp summary(%Progress{step_count: count, remaining_minutes: minutes, path: path}),
    do: "#{step_count(count)}, #{Format.duration(minutes)}, version #{path.version}"

  defp step_count(1), do: "1 step"
  defp step_count(n), do: "#{n} steps"

  defp pace_detail({:ok, %Schedule{finish_on: finish_on}}, today),
    do: Format.date(finish_on, today)

  defp pace_detail({:error, :no_study_time}, _today), do: "no time"

  defp skipped_line(%PathStep{} = step, names) do
    cond do
      PathStep.settled?(step) ->
        "You skipped it."

      is_binary(step.transfer_from) and step.discount > 0 ->
        source = PlanText.skill_name(names, step.transfer_from)
        "#{Format.discount(step.discount)} from #{source} leaves under #{skip_below()}."

      true ->
        "Under #{skip_below()} of study, so uform skips it."
    end
  end

  defp skip_below, do: Format.duration(Estimator.skip_below_minutes())

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:path} width="wide">
      <.header>
        {if @status == :ready, do: @goal_title, else: "Your path"}
        <:subtitle :if={@status == :ready}>
          <span id="path-summary" class="tabular-nums">{summary(@progress)}</span>
        </:subtitle>
      </.header>

      <%= case @status do %>
        <% :loading -> %>
          <.panel id="path-loading" class="p-5 sm:p-6">
            <.skeleton lines={6} label="Loading your path" />
          </.panel>
        <% :no_profile -> %>
          <.empty_state id="no-profile" icon="hero-user-circle" title="No profile yet">
            Tell uform what you know and what you want to learn.
            <:actions>
              <.button navigate={~p"/profile"} id="set-up-profile" variant="primary">
                Set up your profile
              </.button>
            </:actions>
          </.empty_state>
        <% :no_goal -> %>
          <.empty_state id="no-goal" icon="hero-flag" title="No goal yet">
            Pick a goal and uform plans the steps.
            <:actions>
              <.button navigate={~p"/profile?step=goal"} id="pick-goal" variant="primary">
                Pick a goal
              </.button>
            </:actions>
          </.empty_state>
        <% :no_path -> %>
          <.empty_state id="no-path" icon="hero-map" title="No path yet">
            Save your goal again and uform plans the steps.
            <:actions>
              <.button navigate={~p"/profile?step=goal"} id="plan-goal" variant="primary">
                Review your goal
              </.button>
            </:actions>
          </.empty_state>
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

  attr :progress, Progress, required: true
  attr :deadline, Date, default: nil
  attr :today, Date, required: true

  defp plan_fit(assigns) do
    assigns = assign(assigns, :suggestions, suggestions(assigns.progress))

    ~H"""
    <section id="plan-fit" aria-labelledby="plan-fit-title">
      <h2 id="plan-fit-title" class="font-display text-xl font-semibold tracking-tight text-ink">
        Pace and deadline
      </h2>
      <p class="mb-4 text-sm text-ink-muted">
        Each pace finishes on a different date. Switching keeps your steps.
      </p>
      <.segmented
        id="pace"
        label="Pace"
        event="set_pace"
        selected={@progress.selected}
        class="max-w-xl"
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
        class="mt-6 max-w-xl"
      />
      <.panel :if={@suggestions != []} id="suggestions" class="mt-6 max-w-xl p-4 sm:p-5">
        <h3 class="font-display text-base font-semibold text-ink">Finish by your deadline</h3>
        <p class="mt-0.5 text-sm text-ink-muted">
          {Format.pace(@progress.selected)} pace runs past it. Try one of these changes.
        </p>
        <div class="mt-4 flex flex-wrap gap-2">
          <.suggestion :for={suggestion <- @suggestions} suggestion={suggestion} today={@today} />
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
    <.button id={"suggest-pace-#{@pace}"} size="sm" phx-click="set_pace" phx-value-value={@pace}>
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

  attr :planned, :list, required: true, doc: "the done and pending steps, in order"
  attr :progress, Progress, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true

  defp steps(assigns) do
    assigns = assign(assigns, :next_step_id, next_step_id(assigns.progress))

    ~H"""
    <section aria-labelledby="steps-title">
      <div class="mb-4 flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h2 id="steps-title" class="font-display text-xl font-semibold tracking-tight text-ink">
          Steps
        </h2>
        <p class="text-sm text-ink-muted tabular-nums">
          {@progress.done_count} of {@progress.step_count} done
        </p>
      </div>
      <ol id="steps" class="space-y-3">
        <li :for={{step, number} <- Enum.with_index(@planned, 1)}>
          <.path_step
            id={"step-#{step.id}"}
            step={step}
            names={@names}
            state={step_state(step, @next_step_id)}
            remaining={@progress.step_remaining[step.id]}
            position={number}
            origin={@origins[step.skill_key]}
          >
            <:actions :if={step.status == :pending}>
              <.button
                id={"skip-#{step.id}"}
                variant="ghost"
                size="sm"
                phx-click="skip_step"
                phx-value-id={step.id}
              >
                Skip, I know it<span class="sr-only">: {step.name}</span>
              </.button>
            </:actions>
          </.path_step>
        </li>
      </ol>
    </section>
    """
  end

  attr :skipped, :list, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true

  defp skipped(assigns) do
    ~H"""
    <section id="skipped" aria-labelledby="skipped-title">
      <h2 id="skipped-title" class="font-display text-xl font-semibold tracking-tight text-ink">
        Skipped
      </h2>
      <p class="mb-3 text-sm text-ink-muted">You know these well enough to leave them out.</p>
      <.panel class="px-4 sm:px-5">
        <ul class="divide-y divide-line">
          <li :for={step <- @skipped} id={"skipped-#{step.id}"} class="py-3">
            <p class="flex flex-wrap items-center gap-2">
              <span class="font-medium text-ink">{step.name}</span>
              <.origin_tag origin={@origins[step.skill_key]} />
            </p>
            <.level_change from={step.from_level} to={step.to_level} class="mt-1" />
            <p class="mt-1 text-sm text-ink">{skipped_line(step, @names)}</p>
            <p :if={step.transfer_note} class="mt-0.5 text-sm text-ink-muted text-pretty">
              {step.transfer_note}
            </p>
          </li>
        </ul>
      </.panel>
    </section>
    """
  end
end
