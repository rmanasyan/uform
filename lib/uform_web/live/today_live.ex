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

  The notice appears under the control that caused it, so nothing above it
  moves. Mark done, Skip and Undo replace the step the buttons belong to,
  so the server moves focus to what comes next (the `"focus"` event, which
  `app.js` handles once the page is patched): Undo after Mark done or Skip,
  Mark done after Undo.

  Each outcome is announced once. The visible notice is not a live region:
  a notice with Undo is read through Undo's `aria-describedby` when focus
  lands there, and any other notice's text goes into `#notice-live`, a
  status region on the page from the first render, so its first fill is
  announced too.

  Once yesterday is recorded as missed (`Uform.Paths.missed_on?/2`, read
  with the rest, so a reload keeps it), the line above "I missed yesterday"
  says so. The button still acts: a press records nothing new
  (`Uform.Paths.log_missed/2` is idempotent) and says where the plan stands.

  The coach's transfer notes for the current step sit in `#coach-notes`, in
  the session panel under the step's actions and notice. `@notes` maps a
  step id to its `Uform.Coach.Result` (or `:loading` while the call runs).
  Each load asks for the current step's notes once: a stored answer is shown
  as it is, otherwise one `start_async` call goes out, and a reload mid-call
  or a second press of "Ask again" starts nothing. An answer is stored under
  the id it was asked for, so one that arrives after Mark done never shows on
  the next step; it is cached on its own step for later.

  "Check me" opens the readiness check in `#readiness-sheet`. `@readiness` is
  `nil` or `%{step_id, phase, result, questions, answers, grade, error}` with
  `phase` one of `:asking` (questions loading), `:answering`, `:grading`,
  `:graded` and `:self_check` (the questions failed). It holds the id of the
  step it was opened on: an answer that arrives for another step or after the
  sheet closed is dropped, and Mark done in the sheet completes that step,
  never one named by params. A failed call falls back to a self-check list or
  to the answers beside what a good answer covers, each with Mark done.
  """
  use UformWeb, :live_view

  import UformWeb.PathComponents

  alias Uform.Coach
  alias Uform.Coach.{Readiness, ReadinessGrade, Result}
  alias Uform.Paths
  alias Uform.Paths.{PathStep, Progress}
  alias Uform.Planning.Schedule
  alias Uform.Profiles
  alias UformWeb.{CoachText, PlanText, PlanUpdates}

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Today",
        status: :loading,
        progress: nil,
        notice: nil,
        missed_yesterday?: false,
        notes: %{},
        readiness: nil
      )

    {:ok, if(connected?(socket), do: socket |> PlanUpdates.subscribe() |> load(), else: socket)}
  end

  ## Events

  @impl true
  def handle_event("done", %{"id" => id}, socket) when is_binary(id) do
    before = socket.assigns.progress

    case Paths.complete_step(socket.assigns.current_scope, id) do
      {:ok, step} ->
        {:noreply, moved_on(socket, step, :success, "Marked #{step.name} done.", before)}

      {:error, :not_found} ->
        {:noreply, refuse(socket, "That step can't be marked done.")}
    end
  end

  def handle_event("skip", %{"id" => id}, socket) when is_binary(id) do
    before = socket.assigns.progress

    case Paths.skip_step(socket.assigns.current_scope, id) do
      {:ok, step} -> {:noreply, moved_on(socket, step, :info, "Skipped #{step.name}.", before)}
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

  # Asks the coach again, for the current step only and not while it is
  # already asking: a second press changes nothing.
  def handle_event(
        "refresh_notes",
        %{"id" => id},
        %{assigns: %{status: :ready, progress: %Progress{next_step: %PathStep{id: id}}}} = socket
      )
      when is_binary(id) do
    if notes_loading?(socket.assigns.notes[id]),
      do: {:noreply, socket},
      else: {:noreply, start_notes(socket, id)}
  end

  def handle_event("refresh_notes", _params, socket), do: {:noreply, socket}

  # Opens the readiness check for the current step. A check kept for that
  # step (closed with its sheet) reopens as it was, so pressing again makes
  # no second call.
  def handle_event(
        "check_me",
        _params,
        %{assigns: %{status: :ready, progress: %Progress{next_step: %PathStep{id: id}}}} = socket
      ) do
    case socket.assigns.readiness do
      %{step_id: ^id} = readiness ->
        {:noreply, socket |> assign(readiness: %{readiness | open?: true}) |> focus_readiness()}

      _none_or_other ->
        {:noreply, start_questions(socket, id)}
    end
  end

  # The learner's drafts are kept while they answer, so closing loses nothing.
  def handle_event(
        "answers_changed",
        params,
        %{assigns: %{readiness: %{phase: :answering} = readiness}} = socket
      ),
      do:
        {:noreply,
         assign(socket, readiness: settle_error(%{readiness | drafts: typed_answers(params)}))}

  # Ask again on a fallback: the questions again, or the grade again for the
  # same answers. The fallback stays on screen with Ask again busy; `retrying`
  # makes a second press do nothing.
  def handle_event(
        "retry_readiness",
        _params,
        %{assigns: %{readiness: %{phase: :self_check, retrying: false, step_id: id} = r}} = socket
      ),
      do: {:noreply, retry_questions(socket, r, id)}

  def handle_event(
        "retry_readiness",
        _params,
        %{
          assigns: %{
            readiness:
              %{
                phase: :graded,
                retrying: false,
                grade: %Result{status: :fallback},
                answers: answers
              } = r
          }
        } = socket
      ),
      do: {:noreply, retry_grade(socket, r, answers)}

  def handle_event(
        "submit_answers",
        params,
        %{assigns: %{readiness: %{phase: :answering} = readiness}} = socket
      ) do
    typed = typed_answers(params)
    readiness = %{readiness | drafts: typed}

    case Coach.check_answers(typed) do
      {:ok, answers} -> {:noreply, start_grade(socket, readiness, answers)}
      {:error, :bad_answers} -> {:noreply, bad_answers(socket, readiness)}
    end
  end

  # Mark done in the sheet completes the step the check was opened on.
  def handle_event("readiness_done", _params, %{assigns: %{readiness: %{step_id: id}}} = socket) do
    before = socket.assigns.progress

    case Paths.complete_step(socket.assigns.current_scope, id) do
      {:ok, step} ->
        socket = assign(socket, readiness: nil)
        {:noreply, moved_on(socket, step, :success, "Marked #{step.name} done.", before)}

      {:error, :not_found} ->
        {:noreply, socket |> assign(readiness: nil) |> refuse("That step can't be marked done.")}
    end
  end

  # Escape, the X or a click outside hide the sheet. The check is kept while
  # answering and after a real grade; a failure isn't, so the next press asks again.
  def handle_event(
        "close_readiness",
        _params,
        %{assigns: %{readiness: %{} = readiness}} = socket
      ),
      do: {:noreply, assign(socket, readiness: hide_readiness(readiness))}

  # Keep studying ends the check.
  def handle_event("finish_readiness", _params, socket),
    do: {:noreply, assign(socket, readiness: nil)}

  def handle_event(event, _params, socket)
      when event in ~w(check_me answers_changed retry_readiness submit_answers readiness_done close_readiness),
      do: {:noreply, socket}

  # Malformed params (no step id), or a step action with nothing loaded,
  # change nothing; the flash says so.
  def handle_event(event, _params, socket) when event in ~w(done skip log),
    do: {:noreply, refuse(socket, "That step isn't on your path.")}

  @impl true
  def handle_async({:notes, id}, {:ok, {:ok, %Result{} = result}}, socket),
    do: {:noreply, update(socket, :notes, &Map.put(&1, id, result))}

  # the step is gone (replanned away): nothing to show for it
  def handle_async({:notes, id}, {:ok, {:error, :not_found}}, socket),
    do: {:noreply, update(socket, :notes, &Map.delete(&1, id))}

  # a crashed task (a coach bug) still shows the standard notes
  def handle_async({:notes, id}, {:exit, _reason}, socket) do
    case Coach.transfer_notes_fallback(socket.assigns.current_scope, id, :unavailable) do
      {:ok, %Result{} = result} -> {:noreply, update(socket, :notes, &Map.put(&1, id, result))}
      {:error, :not_found} -> {:noreply, update(socket, :notes, &Map.delete(&1, id))}
    end
  end

  def handle_async({:readiness, :questions}, {:ok, {id, {:ok, %Result{} = result}}}, socket),
    do: {:noreply, questions_arrived(socket, id, result)}

  # the step is gone (replanned away)
  def handle_async({:readiness, :questions}, {:ok, {id, {:error, :not_found}}}, socket),
    do: {:noreply, readiness_gone(socket, id)}

  def handle_async({:readiness, :questions}, {:exit, _reason}, socket) do
    case socket.assigns.readiness do
      %{step_id: id} ->
        case Coach.readiness_questions_fallback(socket.assigns.current_scope, id, :unavailable) do
          {:ok, %Result{} = result} -> {:noreply, questions_arrived(socket, id, result)}
          {:error, :not_found} -> {:noreply, readiness_gone(socket, id)}
        end

      nil ->
        {:noreply, socket}
    end
  end

  def handle_async({:readiness, :grade}, {:ok, {id, {:ok, %Result{} = result}}}, socket),
    do: {:noreply, grade_arrived(socket, id, result)}

  def handle_async({:readiness, :grade}, {:ok, {id, {:error, _reason}}}, socket),
    do: {:noreply, readiness_gone(socket, id)}

  def handle_async({:readiness, :grade}, {:exit, _reason}, socket) do
    case socket.assigns.readiness do
      %{step_id: id} -> {:noreply, grade_arrived(socket, id, Coach.grade_fallback(:unavailable))}
      nil -> {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Readiness check

  defp start_questions(socket, id) do
    scope = socket.assigns.current_scope

    socket
    |> assign(readiness: new_readiness(id))
    |> focus_readiness()
    |> start_async({:readiness, :questions}, fn -> {id, Coach.readiness_questions(scope, id)} end,
      supervisor: Uform.TaskSupervisor
    )
  end

  defp retry_questions(socket, readiness, id) do
    scope = socket.assigns.current_scope

    socket
    |> assign(readiness: %{readiness | retrying: true})
    |> start_async({:readiness, :questions}, fn -> {id, Coach.readiness_questions(scope, id)} end,
      supervisor: Uform.TaskSupervisor
    )
  end

  defp retry_grade(
         socket,
         %{step_id: id, questions: %Readiness{} = questions} = readiness,
         answers
       ) do
    scope = socket.assigns.current_scope

    socket
    |> assign(readiness: %{readiness | retrying: true})
    |> start_async(
      {:readiness, :grade},
      fn -> {id, Coach.grade_readiness(scope, id, questions, answers)} end,
      supervisor: Uform.TaskSupervisor
    )
  end

  defp new_readiness(id) do
    %{
      retrying: false,
      step_id: id,
      open?: true,
      phase: :asking,
      result: nil,
      questions: nil,
      self_check: nil,
      drafts: ["", "", ""],
      answers: nil,
      grade: nil,
      error: nil
    }
  end

  # The form stays on screen (read-only) while the answers are graded.
  defp start_grade(
         socket,
         %{step_id: id, questions: %Readiness{} = questions} = readiness,
         answers
       ) do
    scope = socket.assigns.current_scope

    socket
    |> assign(readiness: %{readiness | phase: :grading, answers: answers, error: nil})
    |> focus_readiness()
    |> start_async(
      {:readiness, :grade},
      fn -> {id, Coach.grade_readiness(scope, id, questions, answers)} end,
      supervisor: Uform.TaskSupervisor
    )
  end

  # One message per cause, on the field that needs the fix.
  defp bad_answers(socket, %{drafts: drafts} = readiness) do
    error =
      case Enum.find_index(drafts, &(String.length(String.trim(&1)) > Coach.max_answer_chars())) do
        nil ->
          %{kind: :blank, field: 1, message: "Answer at least one question."}

        index ->
          count = drafts |> Enum.at(index) |> String.trim() |> String.length()

          %{
            kind: :long,
            field: index + 1,
            message:
              "Answer #{index + 1} is #{thousands(count)} characters; keep it to " <>
                "#{thousands(Coach.max_answer_chars())} or fewer."
          }
      end

    socket
    |> assign(readiness: %{readiness | error: error})
    |> push_event("focus", %{to: "#answer-#{error.field}"})
  end

  defp thousands(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp questions_arrived(socket, id, %Result{} = result) do
    case socket.assigns.readiness do
      %{step_id: ^id, phase: phase, retrying: retrying} = readiness
      when phase == :asking or (phase == :self_check and retrying) ->
        readiness =
          case result do
            %Result{status: :ai, value: %Readiness{} = questions} ->
              %{readiness | phase: :answering, result: result, questions: questions}

            %Result{status: :fallback, value: lines} ->
              %{readiness | phase: :self_check, result: result, self_check: lines}
          end

        # a retry that fails again keeps focus on Ask again
        socket
        |> assign(readiness: settle_closed(%{readiness | retrying: false}))
        |> focus_unless_failed_again(phase, result)

      _closed_or_moved_on ->
        socket
    end
  end

  defp grade_arrived(socket, id, %Result{} = result) do
    case socket.assigns.readiness do
      %{step_id: ^id, phase: phase, retrying: retrying} = readiness
      when phase == :grading or (phase == :graded and retrying) ->
        socket
        |> assign(
          readiness: settle_closed(%{readiness | phase: :graded, grade: result, retrying: false})
        )
        |> focus_unless_failed_again(phase, result)

      _closed_or_moved_on ->
        socket
    end
  end

  defp focus_unless_failed_again(socket, phase, result) do
    if phase in [:self_check, :graded] and result.status == :fallback,
      do: socket,
      else: focus_readiness(socket)
  end

  defp readiness_gone(%{assigns: %{readiness: %{step_id: id}}} = socket, id),
    do: socket |> assign(readiness: nil) |> refuse("That step isn't on your path.")

  defp readiness_gone(socket, _other), do: socket

  # What closing leaves behind: nothing after failed questions (so the next
  # press asks again), the answers form after a failed grade, else the check
  # as it is, hidden.
  defp hide_readiness(%{phase: :self_check}), do: nil

  defp hide_readiness(%{phase: :graded, grade: %Result{status: :fallback}} = readiness),
    do: %{readiness | open?: false, phase: :answering, grade: nil, answers: nil, retrying: false}

  defp hide_readiness(readiness), do: %{readiness | open?: false}

  # An answer that lands while the sheet is closed is settled as if it closed then.
  defp settle_closed(%{open?: true} = readiness), do: readiness
  defp settle_closed(readiness), do: hide_readiness(readiness)

  # A corrected answer stops being flagged.
  defp settle_error(%{error: nil} = readiness), do: readiness

  defp settle_error(%{error: %{kind: kind, field: n}, drafts: drafts} = readiness) do
    fixed? =
      case kind do
        :blank -> Enum.any?(drafts, &(String.trim(&1) != ""))
        :long -> String.length(String.trim(Enum.at(drafts, n - 1))) <= Coach.max_answer_chars()
      end

    if fixed?, do: %{readiness | error: nil}, else: readiness
  end

  # Moves focus into the sheet, onto what the phase leaves to do: the loading
  # region (so Tab never reaches the page behind the modal), the first
  # answer, or the lead action of a result.
  defp focus_readiness(%{assigns: %{readiness: %{open?: true} = readiness}} = socket),
    do: push_event(socket, "focus", readiness_focus(readiness))

  defp focus_readiness(socket), do: socket

  # Mark done is focused only after a pass, so Enter never completes a step
  # without evidence; a failure lands on its list.
  defp readiness_focus(%{phase: :asking}), do: %{to: "#readiness-loading"}
  defp readiness_focus(%{phase: :answering}), do: %{to: "#answer-1", end: true}
  defp readiness_focus(%{phase: :grading}), do: %{to: "#submit-answers"}
  defp readiness_focus(%{phase: :self_check}), do: %{to: "#readiness-fallback"}

  defp readiness_focus(%{phase: :graded, grade: %Result{status: :fallback}}),
    do: %{to: "#readiness-fallback"}

  defp readiness_focus(%{phase: :graded, grade: result}),
    do: %{to: if(pass?(result), do: "#readiness-mark-done", else: "#readiness-keep-studying")}

  # A check on a step that isn't current any more (replanned, done elsewhere),
  # or with no path left.
  defp drop_stale_readiness(
         %{assigns: %{readiness: %{step_id: id}, progress: %Progress{next_step: next}}} = socket
       ) do
    if match?(%PathStep{id: ^id}, next), do: socket, else: assign(socket, readiness: nil)
  end

  defp drop_stale_readiness(socket), do: socket

  defp pass?(%Result{status: :ai, value: %ReadinessGrade{pass: pass}}), do: pass
  defp pass?(%Result{}), do: false

  defp typed_answers(%{"answers" => %{} = answers}) do
    for n <- ~w(1 2 3), do: if(is_binary(answers[n]), do: answers[n], else: "")
  end

  defp typed_answers(_params), do: ["", "", ""]

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    socket = assign(socket, missed_yesterday?: Paths.missed_on?(scope, Date.add(today, -1)))

    case Paths.progress(scope, today) do
      {:ok, progress} ->
        socket |> assign_progress(progress) |> drop_stale_readiness() |> ensure_notes()

      {:error, missing} ->
        assign(socket, status: missing, progress: nil, readiness: nil)
    end
  end

  # The current step's notes: kept if already known (or being asked for),
  # else the stored ones, else one call.
  defp ensure_notes(
         %{assigns: %{progress: %Progress{next_step: %PathStep{id: id} = step}, notes: notes}} =
           socket
       ) do
    cond do
      is_map_key(notes, id) -> socket
      cached = Coach.cached_notes(step) -> assign(socket, notes: Map.put(notes, id, cached))
      true -> start_notes(socket, id)
    end
  end

  defp ensure_notes(socket), do: socket

  defp start_notes(socket, id) do
    scope = socket.assigns.current_scope

    socket
    |> update(:notes, &Map.put(&1, id, notes_asking(&1[id])))
    |> start_async({:notes, id}, fn -> Coach.transfer_notes(scope, id) end,
      supervisor: Uform.TaskSupervisor
    )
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
  # an Undo for `step`, which takes the focus the replaced step's buttons had.
  defp moved_on(socket, step, kind, done, before) do
    socket
    |> load()
    |> put_notice(
      kind,
      fn %Progress{} = progress, today ->
        sentences([done, next_sentence(progress), finish_sentence(before, progress, today)])
      end,
      step.id
    )
    |> focus_on(:notice, "#undo")
  end

  defp undone(socket, step) do
    socket
    |> load()
    |> assign(notice: notice(:info, "Undone. #{step.name} is back on your path."))
    |> focus_on(:ready, "#mark-done")
  end

  # Moves focus once the page is patched, if the target is on it.
  defp focus_on(%{assigns: %{notice: %{undo: id}}} = socket, :notice, to) when is_binary(id),
    do: push_event(socket, "focus", %{to: to})

  defp focus_on(%{assigns: %{status: :ready}} = socket, :ready, to),
    do: push_event(socket, "focus", %{to: to})

  defp focus_on(socket, _when, _to), do: socket

  # `before` is the progress the learner acted on, so it holds the step.
  defp logged(socket, session, %Progress{} = before) do
    name =
      Enum.find_value(before.path.steps, &(&1.id == session.step_id && &1.name)) ||
        PlanText.skill_name(socket.assigns.names, session.skill_key)

    done = "Logged #{Format.duration(session.minutes)} on #{name}."
    socket = load(socket)

    # logging only adds time, so it has no Undo
    put_notice(
      socket,
      :success,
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

        assign(socket, notice: notice(kind, text, nil, :missed))

      _no_path ->
        assign(socket, notice: notice(:info, "Marked yesterday as missed.", nil, :missed))
    end
  end

  # A notice built from the re-read progress (none if it vanished).
  defp put_notice(socket, kind, text, undo)

  defp put_notice(
         %{assigns: %{progress: %Progress{} = progress, today: today}} = socket,
         kind,
         text,
         undo
       ),
       do: assign(socket, notice: notice(kind, text.(progress, today), undo))

  defp put_notice(socket, _kind, _text, _undo), do: assign(socket, notice: nil)

  # `undo` is the id of the step the notice's Undo reopens, if any; `at` is
  # where it shows: under the step's actions, or under "I missed yesterday".
  defp notice(kind, text, undo \\ nil, at \\ :step),
    do: %{kind: kind, text: text, undo: undo, at: at}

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

  # "Steady pace, over by 8 days", "Steady pace, 41 days to spare". The
  # finish date itself is in the budget meter, so the line doesn't repeat it.
  defp status_line(%Progress{selected: pace}, schedule, deadline, today),
    do: "#{Format.pace(pace)} pace, #{budget_status(schedule, deadline, today)}"

  defp budget_status(nil, _deadline, _today), do: "no study time"
  defp budget_status(%Schedule{fits_deadline: nil}, _deadline, _today), do: "no deadline"

  defp budget_status(%Schedule{fits_deadline: true, finish_on: finish_on}, deadline, _today) do
    case Date.diff(deadline, finish_on) do
      0 -> "finishing on your deadline"
      spare -> "#{Format.days(spare)} to spare"
    end
  end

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

  # The missed-day zone's line, true on any day: that yesterday is marked,
  # with this week's count (a Monday's yesterday belongs to last week), else
  # this week's missed days and that the plan moved, else what the button
  # does.
  defp missed_line(0, true), do: "Yesterday is marked as missed."

  defp missed_line(n, true),
    do: "Yesterday is marked as missed (#{Format.count(n, "missed day")} this week)."

  defp missed_line(0, false),
    do: "Missed yesterday? Say so, and the plan starts again from today."

  defp missed_line(n, false),
    do: "#{Format.count(n, "missed day")} this week; the plan moved to fit it."

  # What `#notice-live` says: a notice's text, unless Undo carries it.
  defp announcement(%{undo: nil, text: text}), do: text
  defp announcement(_none_or_undo), do: nil

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={:today}>
      <.header>
        <%!-- the local date arrives with the socket, so the UTC date never flashes --%>
        {if @status == :loading, do: "Today", else: Format.long_date(@today)}
        <:subtitle :if={@status == :ready}>
          <span id="today-status">{status_line(@progress, @schedule, @deadline, @today)}</span>
        </:subtitle>
        <%!-- the status line's place while the socket connects, so nothing jumps --%>
        <:subtitle :if={@status == :loading}>
          <span class="skeleton inline-block h-4 w-56 max-w-full align-middle" aria-hidden="true" />
        </:subtitle>
      </.header>

      <%!-- the one live region for outcomes, on the page before it is
           filled; a notice with Undo is read with Undo instead --%>
      <p id="notice-live" role="status" class="sr-only">{announcement(@notice)}</p>

      <%= case @status do %>
        <% :loading -> %>
          <.session_skeleton />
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
          <%!-- after the last Mark done: what happened, with its Undo --%>
          <.notice_toast :if={@notice} notice={@notice} class="mt-4" />
        <% :ready -> %>
          <.session
            progress={@progress}
            schedule={@schedule}
            session_minutes={@session_minutes}
            names={@names}
            origins={@origins}
            today={@today}
            notes={@notes[@progress.next_step.id]}
            notice={@notice}
            missed_yesterday?={@missed_yesterday?}
          />
          <.standing
            progress={@progress}
            schedule={@schedule}
            deadline={@deadline}
            today={@today}
            next_up={@next_up}
          />
          <.readiness_sheet
            :if={@readiness && @readiness.open?}
            readiness={@readiness}
            step={@progress.next_step}
          />
      <% end %>
    </Layouts.app>
    """
  end

  # The one lead panel: when to study, the step to study (its hours left as
  # the reading) with its actions, and a missed day. Each notice comes after
  # the control that caused it (the step's actions, or "I missed yesterday"),
  # so it never pushes that control away.
  attr :progress, Progress, required: true
  attr :schedule, Schedule, default: nil
  attr :session_minutes, :integer, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true
  attr :today, Date, required: true
  attr :notes, :any, default: nil, doc: "the current step's `Result`, or `:loading`"
  attr :notice, :map, default: nil
  attr :missed_yesterday?, :boolean, default: false

  defp session(assigns) do
    assigns = assign(assigns, :step, assigns.progress.next_step)

    ~H"""
    <.panel id="session" tone="today" class="overflow-hidden" aria-labelledby="session-when">
      <div class="px-4 py-4 sm:px-6 sm:pt-5">
        <h2 id="session-when" class="text-lg text-ink">
          {session_title(@schedule, @today, @progress.logged_today)}
        </h2>
        <p class="mt-0.5 text-sm text-ink-muted">
          Log each <.reading minutes={@session_minutes} class="text-ink" /> session as you finish it.
        </p>
      </div>
      <.path_step
        id={"step-#{@step.id}"}
        step={@step}
        names={@names}
        state={:current}
        remaining={@progress.step_remaining[@step.id]}
        origin={@origins[@step.skill_key]}
        lead
        frame={false}
        class="border-t border-line px-4 py-5 sm:px-6"
      >
        <%!-- on phones the actions sit in two columns (Mark done and Log, then
             Check me and Skip); from sm up they share one row --%>
        <:actions>
          <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto sm:flex-wrap sm:items-center">
            <.button
              id="mark-done"
              variant="primary"
              phx-click="done"
              phx-value-id={@step.id}
              class="max-sm:w-full"
            >
              Mark done
            </.button>
            <.button id="log-session" phx-click="log" phx-value-id={@step.id} class="max-sm:w-full">
              Log {Format.duration(@session_minutes)}
            </.button>
            <.button id="check-me" phx-click="check_me" class="max-sm:w-full">
              Check me
            </.button>
            <.button
              id="skip-step"
              variant="ghost"
              phx-click="skip"
              phx-value-id={@step.id}
              class="max-sm:w-full"
            >
              Skip, I know it
            </.button>
          </div>
        </:actions>
      </.path_step>
      <.notice_toast :if={@notice && @notice.at == :step} notice={@notice} inset class="sm:px-6" />
      <.coach_notes
        :if={@notes}
        id="coach-notes"
        result={@notes}
        step_id={@step.id}
        step_name={@step.name}
        minutes={@step.est_minutes}
        names={@names}
        class="border-t border-line px-4 py-4 sm:px-6"
      />
      <%!-- The line comes first, in the DOM and on screen, and always holds a
           sentence, so pressing the button never moves it: on phones the
           line keeps two lines' height on its own row, from sm the button
           sits at the row's end. The button always acts, so it never looks
           disabled; the line says when yesterday is already marked.
           `session_skeleton/1` draws this zone's shape. --%>
      <div
        id="missed"
        class="flex flex-wrap items-center gap-x-4 border-t border-line px-4 py-2 max-sm:gap-y-1 max-sm:pb-4 sm:px-6"
      >
        <p
          id={if @progress.missed_this_week > 0, do: "missed-week", else: "missed-note"}
          class="flex items-center py-1.5 text-sm text-ink-muted text-pretty max-sm:min-h-13 max-sm:basis-full"
        >
          {missed_line(@progress.missed_this_week, @missed_yesterday?)}
        </p>
        <.button id="missed-yesterday" size="sm" phx-click="missed" class="sm:ml-auto">
          I missed yesterday
        </.button>
      </div>
      <.notice_toast
        :if={@notice && @notice.at == :missed}
        notice={@notice}
        inset
        class="sm:px-6"
      />
    </.panel>
    """
  end

  # The readiness check's sheet: the questions loading (drawn in the shape of
  # the answer), the three questions with a textarea each, the grade, or
  # (when a call failed) the self-check and the answers beside what to look
  # for. Every outcome ends in Mark done, which acts on the step the check
  # was opened on. One short status line announces each phase; the body
  # itself is not a live region.
  attr :readiness, :map, required: true
  attr :step, PathStep, required: true

  defp readiness_sheet(assigns) do
    ~H"""
    <.sheet id="readiness-sheet" show on_cancel={JS.push("close_readiness")}>
      <:title>Check what you know</:title>
      <p id="readiness-status" role="status" class="sr-only">{readiness_status(@readiness.phase)}</p>
      <div id="readiness-body">
        <%= case @readiness.phase do %>
          <% :asking -> %>
            <.readiness_loading step={@step} />
          <% phase when phase in [:answering, :grading] -> %>
            <.readiness_form readiness={@readiness} step={@step} />
          <% :self_check -> %>
            <.readiness_self_check readiness={@readiness} step={@step} />
          <% :graded -> %>
            <.readiness_result readiness={@readiness} />
        <% end %>
      </div>
    </.sheet>
    """
  end

  defp readiness_status(:asking), do: "Writing questions"
  defp readiness_status(:answering), do: "Questions ready"
  defp readiness_status(:grading), do: "Checking your answers"
  defp readiness_status(:self_check), do: "Self-check ready"
  defp readiness_status(:graded), do: "Answers checked"

  attr :id, :string, default: "readiness-badge"
  attr :status, :atom, required: true
  attr :label, :string, default: nil
  attr :step, PathStep, required: true

  # The lede: where the questions will land, so the sheet doesn't jump.
  defp readiness_lede(assigns) do
    ~H"""
    <div class="mb-4 space-y-2">
      <.ai_badge id={@id} status={@status} label={@label} />
      <p class="text-sm text-ink-muted text-pretty">
        Three questions about {@step.name}. Answer in your own words, up to 1,000 characters each.
      </p>
    </div>
    """
  end

  attr :step, PathStep, required: true

  # The answer's shape: three prompts over three answer wells. It takes
  # focus, so Tab never reaches the page behind the sheet.
  defp readiness_loading(assigns) do
    ~H"""
    <div id="readiness-loading" tabindex="-1" aria-busy="true" class="outline-none">
      <.readiness_lede status={:loading} label="Writing questions" step={@step} />
      <div :for={n <- 1..3} class="mb-4" aria-hidden="true">
        <div class="skeleton mb-2 h-4 w-full" />
        <div class="skeleton mb-2 h-4 w-3/5" />
        <div class="skeleton h-28 w-full" />
      </div>
      <div class="mt-4 flex sm:justify-end" aria-hidden="true">
        <div class="skeleton h-10 w-full sm:w-40 max-sm:h-11" />
      </div>
    </div>
    """
  end

  attr :readiness, :map, required: true
  attr :step, PathStep, required: true

  defp readiness_form(assigns) do
    assigns =
      assign(assigns,
        busy?: assigns.readiness.phase == :grading,
        form:
          to_form(
            Map.new(Enum.with_index(assigns.readiness.drafts, 1), fn {t, n} -> {"#{n}", t} end),
            as: :answers
          )
      )

    ~H"""
    <.readiness_lede
      status={if @busy?, do: :loading, else: :ai}
      label={if @busy?, do: "Checking your answers"}
      step={@step}
    />
    <.form
      for={@form}
      id="readiness-form"
      phx-change="answers_changed"
      phx-submit="submit_answers"
      aria-busy={to_string(@busy?)}
    >
      <div
        :for={{question, n} <- Enum.with_index(@readiness.questions.questions, 1)}
        id={"question-#{n}"}
        class="mb-1"
      >
        <p id={"question-#{n}-prompt"} class="mb-2 font-medium text-ink text-pretty">
          {n}. <.coach_text text={question.prompt} />
        </p>
        <.input
          id={"answer-#{n}"}
          name={"answers[#{n}]"}
          value={Enum.at(@readiness.drafts, n - 1)}
          type="textarea"
          errors={answer_errors(@readiness.error, n)}
          readonly={@busy?}
          phx-debounce="300"
          aria-labelledby={"question-#{n}-prompt"}
        />
      </div>
      <div class="mt-4 flex flex-col gap-2 sm:flex-row sm:justify-end">
        <.button
          id="submit-answers"
          type="submit"
          variant="primary"
          aria-busy={to_string(@busy?)}
          data-busy-server
          class={@busy? && "cursor-progress"}
        >
          <.icon
            :if={@busy?}
            name="hero-arrow-path-mini"
            class="size-4 shrink-0 motion-safe:animate-spin"
          /> Check my answers
        </.button>
      </div>
    </.form>
    """
  end

  defp answer_errors(%{field: n, message: message}, n), do: [message]
  defp answer_errors(_error, _n), do: []

  attr :readiness, :map, required: true
  attr :step, PathStep, required: true

  defp readiness_self_check(assigns) do
    ~H"""
    <div id="readiness-fallback" tabindex="-1" class="outline-none">
      <div id="readiness-self-check-note" class="mb-4 space-y-2">
        <.readiness_fallback_head reason={@readiness.result.reason} busy?={@readiness.retrying} />
        <p class="text-sm text-ink-muted text-pretty">
          The coach couldn't write questions. Can you do each of these on {@step.name} without help?
        </p>
      </div>
      <ol id="readiness-self-check" class="list-decimal space-y-2 pl-5 text-ink text-pretty">
        <li :for={line <- @readiness.self_check}>{line}</li>
      </ol>
      <.readiness_actions primary={:mark_done} />
    </div>
    """
  end

  attr :readiness, :map, required: true

  defp readiness_result(assigns) do
    assigns = assign(assigns, :result, assigns.readiness.grade)

    ~H"""
    <div id="readiness-result">
      <%= case @result do %>
        <% %Result{status: :ai, value: %ReadinessGrade{} = grade} -> %>
          <.ai_badge id="readiness-badge" status={:ai} />
          <p id="readiness-verdict" class="mt-3 text-lg text-ink">
            <%= if grade.pass do %>
              You're ready for the next step.
            <% else %>
              Not quite yet. A little more study first.
            <% end %>
          </p>
          <ul
            :if={grade.feedback != []}
            id="readiness-feedback"
            class="mt-3 list-disc space-y-1 pl-5 text-sm text-ink"
          >
            <li :for={item <- grade.feedback}><.coach_text text={item} /></li>
          </ul>
          <.readiness_actions
            primary={if grade.pass, do: :mark_done, else: :keep_studying}
            pass={grade.pass}
          />
        <% %Result{} = fallback -> %>
          <div id="readiness-fallback" tabindex="-1" class="outline-none">
            <.readiness_fallback_head reason={fallback.reason} busy?={@readiness.retrying} />
            <p class="mt-3 text-sm text-ink-muted text-pretty">
              The coach couldn't grade your answers. Compare each with what a good answer covers, then decide.
            </p>
            <ol
              id="readiness-compare"
              class="mt-3 list-decimal divide-y divide-line border-y border-line pl-5"
            >
              <li
                :for={{question, n} <- Enum.with_index(@readiness.questions.questions, 1)}
                id={"compare-#{n}"}
                class="py-3"
              >
                <p class="font-medium text-ink text-pretty"><.coach_text text={question.prompt} /></p>
                <div class="mt-2 grid gap-3 text-sm sm:grid-cols-2">
                  <div>
                    <p class="text-ink-muted">Your answer</p>
                    <%!-- one line: pre-line would keep the template's newline --%>
                    <p
                      id={"compare-#{n}-answer"}
                      class="mt-0.5 text-ink whitespace-pre-line wrap-break-word"
                      phx-no-format
                    >{blank_answer(Enum.at(@readiness.answers, n - 1))}</p>
                  </div>
                  <div>
                    <p class="text-ink-muted">Look for</p>
                    <p class="mt-0.5 text-ink text-pretty">
                      <.coach_text text={question.look_for} />
                    </p>
                  </div>
                </div>
              </li>
            </ol>
            <.readiness_actions primary={:mark_done} />
          </div>
      <% end %>
    </div>
    """
  end

  attr :reason, :atom, required: true
  attr :busy?, :boolean, default: false

  # The "Self-check" badge with its reason and Ask again, as the coach notes have it.
  defp readiness_fallback_head(assigns) do
    ~H"""
    <div class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1 max-sm:min-h-11">
      <.ai_badge
        id="readiness-badge"
        status={:fallback}
        label="Self-check"
        reason={CoachText.reason(@reason)}
      />
      <.button
        id="readiness-retry"
        variant="ghost"
        size="sm"
        phx-click="retry_readiness"
        aria-label="Ask again: readiness check"
        aria-busy={to_string(@busy?)}
        data-busy-server
        class={["sm:-mr-3", @busy? && "cursor-progress"]}
      >
        <.icon
          :if={@busy?}
          name="hero-arrow-path-mini"
          class="size-4 shrink-0 motion-safe:animate-spin"
        /> Ask again
      </.button>
    </div>
    """
  end

  defp blank_answer(""), do: "No answer"
  defp blank_answer(text), do: text

  # `primary` is the action to lead with: after a pass or a failed call it is
  # Mark done; after a fail it is Keep studying, with Mark done as the
  # learner's own call. A pass has nothing to keep studying.
  attr :primary, :atom, required: true
  attr :pass, :boolean, default: false

  defp readiness_actions(assigns) do
    ~H"""
    <div class="mt-6 flex flex-col gap-2 sm:flex-row sm:justify-end">
      <.button
        :if={not @pass}
        id="readiness-keep-studying"
        variant={if @primary == :keep_studying, do: "primary", else: "secondary"}
        phx-click="finish_readiness"
      >
        Keep studying
      </.button>
      <.button
        id="readiness-mark-done"
        variant={if @primary == :mark_done, do: "primary", else: "secondary"}
        phx-click="readiness_done"
      >
        Mark done
      </.button>
    </div>
    """
  end

  # What the last action did, with an Undo after Mark done or Skip (described
  # by the text, since focus moves to it). `inset` draws it as the session
  # panel's zone under the actions. Not a live region: Undo or `#notice-live`
  # reads it, once.
  attr :notice, :map, required: true
  attr :inset, :boolean, default: false
  attr :class, :any, default: nil

  defp notice_toast(assigns) do
    ~H"""
    <.toast id="notice" kind={@notice.kind} inset={@inset} live={false} class={@class}>
      <span id="notice-text">{@notice.text}</span>
      <%!-- focus moves here after Mark done or Skip, so the outcome is read with it --%>
      <div :if={@notice.undo} class="mt-2">
        <.button id="undo" size="sm" phx-click="undo" aria-describedby="notice-text">Undo</.button>
      </div>
    </.toast>
    """
  end

  # Beneath the session: the path's remaining hours and finish date against
  # the deadline, then the step after this one and the steps done.
  attr :progress, Progress, required: true
  attr :schedule, Schedule, default: nil
  attr :deadline, Date, default: nil
  attr :today, Date, required: true
  attr :next_up, :any, required: true, doc: "the pending step after the current one, or nil"

  defp standing(assigns) do
    ~H"""
    <section id="standing" aria-labelledby="standing-title" class="mt-10">
      <div class="flex flex-wrap items-center justify-between gap-x-4">
        <h2 id="standing-title" class="text-lg text-ink">Your path</h2>
        <.text_link navigate={~p"/path"} id="see-path" class="text-sm">
          See the whole path
        </.text_link>
      </div>
      <.budget_meter
        id="budget"
        today={@today}
        finish_on={PlanText.finish_on(@progress)}
        deadline={@deadline}
        remaining_minutes={@progress.remaining_minutes}
        class="mt-3"
      />
      <.text_link
        :if={@schedule && @schedule.fits_deadline == false}
        navigate={~p"/path#suggestions"}
        id="fix-budget"
        class="mt-2 text-sm"
      >
        Get back on schedule
      </.text_link>
      <div class="mt-6 divide-y divide-line border-y border-line text-sm">
        <div id="next-up" class="flex items-baseline gap-x-4 py-3">
          <p class="w-20 shrink-0 text-ink-muted">Next up</p>
          <%= if @next_up do %>
            <p class="min-w-0 flex-1 font-medium text-ink">{@next_up.name}</p>
            <.reading minutes={@progress.step_remaining[@next_up.id]} class="text-ink" />
          <% else %>
            <p class="min-w-0 flex-1 text-ink-muted">
              Nothing after this. It's the last step of your path.
            </p>
          <% end %>
        </div>
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2 py-3">
          <p id="steps-done" class="text-ink-muted">
            <.reading text={"#{@progress.done_count} of #{@progress.step_count}"} class="text-ink" />
            steps done
          </p>
          <.progress_bar
            id="steps-progress"
            value={@progress.done_count}
            max={@progress.step_count}
            label="Steps done"
            class="min-w-32 flex-1"
          />
        </div>
      </div>
    </section>
    """
  end

  # The loaded layout's shape while the socket connects: the session panel
  # with its missed-day zone, then "Your path".
  defp session_skeleton(assigns) do
    ~H"""
    <div id="today-loading" role="status" aria-label="Loading today's session" aria-busy="true">
      <div class="rounded-card border border-line bg-surface">
        <%!-- each placeholder centred in its text's line box --%>
        <div class="px-4 py-4 sm:px-6 sm:pt-5">
          <div class="flex h-7 items-center"><div class="skeleton h-5 w-52 max-w-full" /></div>
          <div class="mt-0.5 flex h-5 items-center">
            <div class="skeleton h-3.5 w-72 max-w-full" />
          </div>
        </div>
        <div class="flex gap-3 border-t border-line px-4 py-5 sm:gap-6 sm:px-6">
          <div class="skeleton size-7 shrink-0" />
          <div class="min-w-0 flex-1">
            <div class="skeleton h-6 w-40 max-w-full" />
            <div class="skeleton mt-2.5 h-3.5 w-28" />
            <div class="skeleton mt-4 h-9 w-24 sm:hidden" />
            <div class="skeleton mt-5 h-2 w-full" />
            <div class="skeleton mt-3 h-3.5 w-48 max-w-full" />
            <div class="skeleton mt-3 h-3.5 w-full" />
            <%!-- the actions: on phones Skip takes a row of its own --%>
            <div class="mt-5 flex flex-wrap gap-2">
              <div class="skeleton h-10 w-28 max-sm:h-11 max-sm:flex-1" />
              <div class="skeleton h-10 w-28 max-sm:h-11 max-sm:flex-1" />
              <div class="skeleton h-11 w-full sm:hidden" />
            </div>
          </div>
          <div class="skeleton hidden h-9 w-24 sm:block" />
        </div>
        <%!-- #missed's shape: the line (two lines' height on phones), then
             the button, on its own row on phones --%>
        <div
          id="today-loading-missed"
          class="flex flex-wrap items-center gap-x-4 border-t border-line px-4 py-2 max-sm:gap-y-1 max-sm:pb-4 sm:px-6"
        >
          <div class="flex h-8 items-center max-sm:h-13 max-sm:basis-full">
            <div class="skeleton h-3.5 w-64 max-w-full" />
          </div>
          <div class="skeleton h-8 w-36 max-sm:h-11 sm:ml-auto" />
        </div>
      </div>
      <div class="mt-10 flex items-center justify-between gap-4">
        <div class="skeleton h-5 w-24" />
        <div class="skeleton h-3.5 w-32" />
      </div>
      <div class="skeleton mt-4 h-5 w-72 max-w-full" />
      <div class="skeleton mt-4 h-2 w-full" />
      <div class="mt-6 divide-y divide-line border-y border-line">
        <div class="py-4"><div class="skeleton h-3.5 w-56 max-w-full" /></div>
        <div class="py-4"><div class="skeleton h-3.5 w-full" /></div>
      </div>
    </div>
    """
  end
end
