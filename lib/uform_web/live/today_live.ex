defmodule UformWeb.TodayLive do
  @moduledoc """
  Today (C4): the one session to do now, opened before standup. The current
  step with Mark done, Log a session and Skip, a way to say yesterday was
  missed, the step after it, and the remaining time and finish date.

  Everything comes from `Uform.Paths.progress/2` as of `@today`. Each action
  records progress on the active version, re-reads, and replaces the in-page
  notice with its impact: the next step, the new finish date and how far it
  moved. After Mark done or Skip the notice offers Undo
  (`Uform.Paths.reopen_step/2`). None of them changes the plan's inputs
  (schedules are derived on read), so nothing is replanned. PubSub messages
  only re-read.
  """
  use UformWeb, :live_view

  import UformWeb.PathComponents

  alias Uform.Paths
  alias Uform.Paths.Progress
  alias Uform.Planning.Schedule
  alias Uform.Profiles
  alias UformWeb.{PlanText, PlanUpdates}

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Today", status: :loading, progress: nil, notice: nil)
    {:ok, if(connected?(socket), do: socket |> PlanUpdates.subscribe() |> load(), else: socket)}
  end

  ## Events

  @impl true
  def handle_event("done", %{"id" => id}, socket) when is_binary(id) do
    before = socket.assigns.progress

    case Paths.complete_step(socket.assigns.current_scope, id) do
      {:ok, step} -> {:noreply, moved_on(socket, step, "Marked #{step.name} done.", before)}
      {:error, :not_found} -> {:noreply, refuse(socket, "That step can't be marked done.")}
    end
  end

  def handle_event("skip", %{"id" => id}, socket) when is_binary(id) do
    before = socket.assigns.progress

    case Paths.skip_step(socket.assigns.current_scope, id) do
      {:ok, step} -> {:noreply, moved_on(socket, step, "Skipped #{step.name}.", before)}
      {:error, :not_found} -> {:noreply, refuse(socket, "That step can't be skipped.")}
    end
  end

  # Undo acts on the step the notice names, never on a step id from params.
  def handle_event("undo", _params, %{assigns: %{notice: %{undo: step_id}}} = socket)
      when is_binary(step_id) do
    case Paths.reopen_step(socket.assigns.current_scope, step_id) do
      {:ok, step} -> {:noreply, undone(socket, step)}
      {:error, :not_found} -> {:noreply, refuse(socket, "That can't be undone any more.")}
    end
  end

  def handle_event("undo", _params, socket),
    do: {:noreply, refuse(socket, "There's nothing to undo.")}

  def handle_event("log", %{"id" => id}, %{assigns: %{status: :ready}} = socket)
      when is_binary(id) do
    %{current_scope: scope, today: today, session_minutes: minutes, progress: before} =
      socket.assigns

    case Paths.log_session(scope, id, minutes, today) do
      {:ok, session} -> {:noreply, logged(socket, session, before)}
      {:error, :not_found} -> {:noreply, refuse(socket, "Can't log time on that step.")}
      {:error, _changeset} -> {:noreply, refuse(socket, "Couldn't log that session. Try again.")}
    end
  end

  def handle_event("missed", _params, socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.log_missed(scope, Date.add(today, -1)) do
      {:ok, _session} -> {:noreply, rescheduled(socket)}
      {:error, :no_path} -> {:noreply, refuse(socket, "There's no path to reschedule yet.")}
    end
  end

  # Malformed params (no step id), or a step action with nothing loaded,
  # change nothing; the flash says so.
  def handle_event(event, _params, socket) when event in ~w(done skip log),
    do: {:noreply, refuse(socket, "That step isn't on your path.")}

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.progress(scope, today) do
      {:ok, progress} -> assign_progress(socket, progress)
      {:error, missing} -> assign(socket, status: missing, progress: nil)
    end
  end

  defp assign_progress(socket, progress) do
    scope = socket.assigns.current_scope
    # the one profile read of a load (Paths.progress/2 reads its own)
    profile = Profiles.get_profile(scope)
    graph = Profiles.graph(scope)

    assign(socket,
      status: if(progress.next_step, do: :ready, else: :complete),
      progress: progress,
      schedule: PlanText.selected_schedule(progress),
      session_minutes: profile.session_minutes,
      deadline: profile.deadline,
      names: PlanText.names(graph),
      origins: PlanText.origins(graph),
      next_up: following_step(progress)
    )
  end

  ## Outcomes

  defp refuse(socket, message), do: socket |> assign(notice: nil) |> put_flash(:error, message)

  # After done or skip: what comes next and where the finish date went, with
  # an Undo for `step`.
  defp moved_on(socket, step, done, before) do
    socket = load(socket)

    put_success(
      socket,
      fn %Progress{} = progress, today ->
        sentences([done, next_sentence(progress), finish_sentence(before, progress, today)])
      end,
      step.id
    )
  end

  defp undone(socket, step) do
    socket
    |> load()
    |> assign(notice: notice(:info, "Undone. #{step.name} is back on your path."))
  end

  # `before` is the progress the learner acted on, so it holds the step.
  defp logged(socket, session, %Progress{} = before) do
    name =
      Enum.find_value(before.path.steps, &(&1.id == session.step_id && &1.name)) ||
        PlanText.skill_name(socket.assigns.names, session.skill_key)

    done = "Logged #{Format.duration(session.minutes)} on #{name}."
    socket = load(socket)

    # logging only adds time, so it has no Undo
    put_success(
      socket,
      fn %Progress{} = progress, today ->
        left = left_sentence(progress.step_remaining[session.step_id])
        sentences([done, left, finish_sentence(before, progress, today)])
      end,
      nil
    )
  end

  defp rescheduled(socket) do
    socket = load(socket)

    case socket.assigns do
      %{progress: %Progress{}, schedule: schedule, deadline: deadline, today: today} ->
        kind = if schedule && schedule.fits_deadline == false, do: :warn, else: :info

        text =
          sentences(["Marked yesterday as missed.", restart_sentence(schedule, deadline, today)])

        assign(socket, notice: notice(kind, text))

      _no_path ->
        assign(socket, notice: notice(:info, "Marked yesterday as missed."))
    end
  end

  # A success notice built from the re-read progress (none if it vanished).
  defp put_success(socket, text, undo)

  defp put_success(
         %{assigns: %{progress: %Progress{} = progress, today: today}} = socket,
         text,
         undo
       ),
       do: assign(socket, notice: notice(:success, text.(progress, today), undo))

  defp put_success(socket, _text, _undo), do: assign(socket, notice: nil)

  # `undo` is the id of the step the notice's Undo reopens, if any.
  defp notice(kind, text, undo \\ nil), do: %{kind: kind, text: text, undo: undo}

  ## Derivations

  # The pending step after the current one.
  defp following_step(%Progress{path: path}) do
    path.steps |> Enum.filter(&(&1.status == :pending)) |> Enum.at(1)
  end

  defp over_days(%Schedule{finish_on: finish_on}, deadline), do: Date.diff(finish_on, deadline)

  ## Text

  defp sentences(parts), do: parts |> Enum.reject(&is_nil/1) |> Enum.join(" ")

  defp next_sentence(%Progress{next_step: nil}), do: "That was the last step."
  defp next_sentence(%Progress{next_step: step}), do: "Next: #{step.name}."

  # "Finish Thu 8 Jul, 2 days sooner." against the finish date before the action.
  defp finish_sentence(before, %Progress{} = progress, today) do
    case PlanText.finish_on(progress) do
      nil -> nil
      finish_on -> "Finish #{Format.date(finish_on, today)}#{shift(before, finish_on)}."
    end
  end

  defp shift(%Progress{} = before, finish_on) do
    case PlanText.finish_on(before) do
      %Date{} = was when was != finish_on -> ", " <> Format.days_shift(Date.diff(finish_on, was))
      _same_or_none -> ""
    end
  end

  defp shift(nil, _finish_on), do: ""

  defp left_sentence(nil), do: nil
  defp left_sentence(0), do: "That covers this step's estimate. Mark it done when you're ready."
  defp left_sentence(minutes), do: "#{Format.duration(minutes)} left on this step."

  # "The plan starts again from today: finishing Thu 8 Jul 2027, still
  # within budget." The budget part is left out without a deadline.
  defp restart_sentence(nil, _deadline, _today), do: nil
  defp restart_sentence(%Schedule{finish_on: nil}, _deadline, _today), do: nil

  defp restart_sentence(%Schedule{finish_on: finish_on} = schedule, deadline, today) do
    budget =
      case schedule.fits_deadline do
        true -> ", still within budget"
        false -> ", over by #{Format.days(over_days(schedule, deadline))}"
        nil -> ""
      end

    "The plan starts again from today: finishing #{Format.date(finish_on, today)}#{budget}."
  end

  # "Steady pace, over by 8 days", "Steady pace, on track for Thu 8 Jul".
  defp status_line(%Progress{selected: pace}, schedule, deadline, today),
    do: "#{Format.pace(pace)} pace, #{budget_status(schedule, deadline, today)}"

  defp budget_status(nil, _deadline, _today), do: "no study time"
  defp budget_status(%Schedule{fits_deadline: nil}, _deadline, _today), do: "no deadline"

  defp budget_status(%Schedule{fits_deadline: true, finish_on: finish_on}, _deadline, today),
    do: "on track for #{Format.date(finish_on, today)}"

  defp budget_status(%Schedule{fits_deadline: false} = schedule, deadline, _today),
    do: "over by #{Format.days(over_days(schedule, deadline))}"

  # "Today: 1 h", "Today: 35 min left of 1 h", "Today's 1 h is done".
  defp session_title(nil, _today, _logged), do: "No study time planned"

  defp session_title(%Schedule{} = schedule, today, logged) do
    case PlanText.today_progress(schedule, today, logged) do
      {:today, total, total} -> "Today: #{Format.duration(total)}"
      {:today, total, 0} -> "Today's #{Format.duration(total)} is done"
      {:today, total, left} -> "Today: #{Format.duration(left)} left of #{Format.duration(total)}"
      {:next, date} -> "Next session #{Format.date(date, today)}"
      :none -> "No session planned"
    end
  end

  defp missed_line(1), do: "1 missed day this week. The plan has already moved."
  defp missed_line(n), do: "#{n} missed days this week. The plan has already moved."

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:today}>
      <.header>
        <%!-- the local date arrives with the socket, so the UTC date never flashes --%>
        {if @status == :loading, do: "Today", else: Format.long_date(@today)}
        <:subtitle :if={@status == :ready}>
          <span id="today-status">{status_line(@progress, @schedule, @deadline, @today)}</span>
        </:subtitle>
      </.header>

      <.toast :if={@notice} id="notice" kind={@notice.kind} class="mb-6">
        {@notice.text}
        <div :if={@notice.undo} class="mt-2">
          <.button id="undo" size="sm" phx-click="undo">Undo</.button>
        </div>
      </.toast>

      <%= case @status do %>
        <% :loading -> %>
          <.panel id="today-loading" class="p-5 sm:p-6">
            <.skeleton lines={5} label="Loading today's session" />
          </.panel>
        <% :no_profile -> %>
          <.setup_needed status={:no_profile} />
        <% :no_goal -> %>
          <.setup_needed status={:no_goal}>Pick a goal and uform plans your sessions.</.setup_needed>
        <% :no_path -> %>
          <.setup_needed status={:no_path}>
            Save your goal again and uform plans your sessions.
          </.setup_needed>
        <% :complete -> %>
          <.empty_state id="path-complete" icon="hero-trophy" title="Path complete">
            Every step is done or skipped. See what you studied and how the plan changed.
            <:actions>
              <.button navigate={~p"/progress"} id="see-progress" variant="primary">
                See your progress
              </.button>
            </:actions>
          </.empty_state>
        <% :ready -> %>
          <div class="space-y-8">
            <.session
              progress={@progress}
              schedule={@schedule}
              session_minutes={@session_minutes}
              names={@names}
              origins={@origins}
              today={@today}
            />
            <.next_up step={@next_up} progress={@progress} />
            <.standing
              progress={@progress}
              schedule={@schedule}
              deadline={@deadline}
              today={@today}
            />
          </div>
      <% end %>
    </Layouts.app>
    """
  end

  attr :progress, Progress, required: true
  attr :schedule, Schedule, default: nil
  attr :session_minutes, :integer, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true
  attr :today, Date, required: true

  defp session(assigns) do
    assigns = assign(assigns, :step, assigns.progress.next_step)

    ~H"""
    <.panel id="session" tone="today" class="p-4 sm:p-6" aria-labelledby="session-when">
      <h2 id="session-when" class="font-display text-xl font-semibold tracking-tight text-ink">
        {session_title(@schedule, @today, @progress.logged_today)}
      </h2>
      <p class="mt-0.5 text-sm text-ink-muted">
        Log each {Format.duration(@session_minutes)} session as you finish it.
      </p>
      <.path_step
        id={"step-#{@step.id}"}
        step={@step}
        names={@names}
        state={:current}
        remaining={@progress.step_remaining[@step.id]}
        origin={@origins[@step.skill_key]}
        class="mt-4"
      >
        <:actions>
          <.button id="mark-done" variant="primary" phx-click="done" phx-value-id={@step.id}>
            Mark done
          </.button>
          <.button id="log-session" phx-click="log" phx-value-id={@step.id}>
            Log {Format.duration(@session_minutes)}
          </.button>
          <.button id="skip-step" variant="ghost" phx-click="skip" phx-value-id={@step.id}>
            Skip, I know it
          </.button>
        </:actions>
      </.path_step>
      <div class="mt-4 flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <p :if={@progress.missed_this_week > 0} id="missed-week" class="text-sm text-ink-muted">
          {missed_line(@progress.missed_this_week)}
        </p>
        <.button id="missed-yesterday" variant="ghost" size="sm" phx-click="missed" class="ml-auto">
          I missed yesterday
        </.button>
      </div>
    </.panel>
    """
  end

  attr :step, :any, required: true, doc: "the pending step after the current one, or nil"
  attr :progress, Progress, required: true

  defp next_up(assigns) do
    ~H"""
    <section id="next-up" aria-labelledby="next-up-title">
      <h2 id="next-up-title" class="font-display text-lg font-semibold tracking-tight text-ink">
        Next up
      </h2>
      <p :if={@step} class="mt-1 flex flex-wrap items-baseline gap-x-2">
        <span class="font-medium text-ink">{@step.name}</span>
        <span class="text-sm text-ink-muted tabular-nums">
          {Format.duration(@progress.step_remaining[@step.id])}
        </span>
      </p>
      <p :if={!@step} class="mt-1 text-sm text-ink-muted">
        Nothing after this. It's the last step of your path.
      </p>
    </section>
    """
  end

  attr :progress, Progress, required: true
  attr :schedule, Schedule, default: nil
  attr :deadline, Date, default: nil
  attr :today, Date, required: true

  defp standing(assigns) do
    ~H"""
    <section id="standing" aria-labelledby="standing-title" class="space-y-5">
      <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h2 id="standing-title" class="font-display text-lg font-semibold tracking-tight text-ink">
          Your path
        </h2>
        <.link
          navigate={~p"/path"}
          id="see-path"
          class="rounded-control text-sm font-medium text-primary hover:underline"
        >
          See the whole path
        </.link>
      </div>
      <div>
        <p id="steps-done" class="mb-2 text-sm text-ink-muted tabular-nums">
          {@progress.done_count} of {@progress.step_count} steps done
        </p>
        <.progress_bar
          id="steps-progress"
          value={@progress.done_count}
          max={@progress.step_count}
          label="Steps done"
        />
      </div>
      <.budget_meter
        id="budget"
        today={@today}
        finish_on={PlanText.finish_on(@progress)}
        deadline={@deadline}
        remaining_minutes={@progress.remaining_minutes}
      />
      <.link
        :if={@schedule && @schedule.fits_deadline == false}
        navigate={~p"/path#suggestions"}
        id="fix-budget"
        class="inline-block rounded-control text-sm font-medium text-primary hover:underline"
      >
        Get back on schedule
      </.link>
    </section>
    """
  end
end
