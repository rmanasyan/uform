defmodule UformWeb.ProfileLive do
  @moduledoc """
  The profile (C1): the skills you have, your goal and your week, as three
  steps on `/profile?step=skills|goal|availability`.

  Without a profile it is a wizard: Next and Back keep the answers in
  assigns and save nothing, and "Build my path" saves the profile, sets the
  goal and plans version 1. With a profile each step saves on its own:
  saving skills or the goal replans (a new path version when the plan
  changed); saving the week doesn't, because schedules are derived on read.

  The answers are held as string-keyed attrs (`@params`), the shape
  `Uform.Profiles.save_profile/2` takes; `@form` is always rebuilt from them.
  In edit mode an "Unsaved changes" bar holds the step's save button while
  the step's answers differ from the saved profile. With no path yet (a
  build whose plan failed) the goal step's Save stays live at rest, so
  saving the same goal plans it: the "No path yet" state sends you there.

  The goal step also takes a goal in the learner's own words ("Describe it"):
  "Find the skills" asks the coach (`Uform.Coach.interpret_goal/2`) in an
  async task, and its proposal (the AI's reading, or the keyword match when
  the AI gives nothing usable) shows above the templates with an `ai_badge`.
  Its skills are marked known against what saving would plan from: in edit
  mode the saved levels raised by steps already done (`Uform.Paths.known_levels/1`).
  Picking the proposal and saving adopts it (`Uform.Coach.adopt_goal/3`). A
  reading that is the saved goal's own template says so and keeps the saved
  goal picked: adopting it would only swap the template for an equal goal
  of its own, and replan.

  In edit mode the goal step links to a skill map for a field outside
  software (`UformWeb.DomainLive`, which needs a saved profile to plan on).
  A skill map's goal (source `:pack`) shows as the current goal with no
  template picked, whatever its title, like an adopted reading.

  A step change replaces the step's controls, so focus moves to the new
  step's head; a failed build or save focuses the first invalid field; and a
  removed skill's focus moves to the next row's remove button (or the
  search): the `"focus"` event, which `assets/js/app.js` handles once the
  page is patched.
  """
  use UformWeb, :live_view

  alias Uform.Coach
  alias Uform.Coach.{GoalInterpretation, Result}
  alias Uform.Paths
  alias Uform.Profiles
  alias Uform.Profiles.{Goal, Profile}
  alias Uform.Skills.Catalog
  alias UformWeb.{CoachText, CoreComponents, PlanText, PlanUpdates}

  @steps [skills: "Skills", goal: "Goal", availability: "Your week"]
  @kinds [role: "Roles", project: "Projects", stack: "Stacks"]
  @scalar_fields ~w(display_name experience_years weekly_minutes session_minutes study_days pace deadline)
  @skills_fields ~w(display_name experience_years skills)
  @availability_fields ~w(weekly_minutes session_minutes study_days pace deadline)
  @changed_fields %{
    skills: [:display_name, :experience_years, :skills],
    availability: [:weekly_minutes, :session_minutes, :study_days, :pace, :deadline]
  }
  @weekly_minutes [60, 90, 120, 180, 240, 300, 360, 480, 600]
  # From md a skill row is one line: name, level, years, remove; the list's
  # column heads share the template, so they line up.
  @skill_columns "md:grid-cols-[minmax(0,1fr)_18.5rem_4rem_1.5rem] md:gap-x-4"
  @session_minutes [15, 20, 25, 30, 45, 60]

  @new_params %{
    "display_name" => "",
    "experience_years" => 0,
    "weekly_minutes" => 120,
    "session_minutes" => 20,
    "study_days" => [1, 2, 3, 4, 5],
    "pace" => "steady",
    "deadline" => nil,
    "skills" => []
  }

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Profile",
        step: :skills,
        loaded?: false,
        patched?: false,
        focus_invalid?: false,
        known_levels: nil
      )

    {:ok, if(connected?(socket), do: load(socket), else: socket)}
  end

  defp load(socket) do
    profile = Profiles.get_profile(socket.assigns.current_scope)

    socket
    |> PlanUpdates.subscribe()
    |> assign(loaded?: true, goal_error?: false, goal_groups: goal_groups())
    |> assign(
      proposal: nil,
      proposal_text: "",
      proposal_picked?: false,
      proposal_saved?: false,
      goal_picks: 0,
      asked_at: 0
    )
    |> assign_describe("", nil)
    |> assign_profile(profile)
    |> assign_goal(goal_key(profile))
    |> assign_form(initial_params(profile))
    |> assign_search("")
    |> assign_path_version()
    |> assign_known_levels()
  end

  # The first params set the step. A failed build sends you to the step to
  # fix and focuses its first invalid field; any other change of step moves
  # focus to the new step's head, since the old step's controls are gone.
  @impl true
  def handle_params(params, _uri, socket) do
    step = parse_step(params["step"])

    socket =
      cond do
        socket.assigns.focus_invalid? -> focus_first_invalid(socket)
        socket.assigns.patched? and step != socket.assigns.step -> focus_head(socket, step)
        true -> socket
      end

    {:noreply, assign(socket, step: step, patched?: true, focus_invalid?: false)}
  end

  defp focus_head(socket, step), do: push_event(socket, "focus", %{to: "##{step}-title"})

  defp focus_first_invalid(socket),
    do: push_event(socket, "focus", %{to: ":is(input, select, textarea)[aria-invalid=true]"})

  @impl true
  def handle_event("search", %{"q" => query}, socket) when is_binary(query),
    do: {:noreply, assign_search(socket, query)}

  def handle_event("search", _params, socket), do: {:noreply, socket}

  def handle_event("add_first", _params, socket) do
    case socket.assigns.results do
      [{key, _name} | _] -> {:noreply, add_skill(socket, key)}
      [] -> {:noreply, socket}
    end
  end

  def handle_event("add_skill", %{"key" => key}, socket) when is_binary(key),
    do: {:noreply, add_skill(socket, key)}

  def handle_event("add_skill", _params, socket),
    do: {:noreply, put_flash(socket, :error, "That skill isn't in the catalog.")}

  def handle_event("remove_skill", %{"key" => key}, socket) when is_binary(key),
    do: {:noreply, remove_skill(socket, key)}

  def handle_event("remove_skill", _params, socket),
    do: {:noreply, put_flash(socket, :error, "That skill isn't on your list.")}

  def handle_event("validate", params, socket), do: {:noreply, put_params(socket, params)}

  def handle_event("pick_goal", params, socket) do
    socket = put_goal(socket, params)
    {:noreply, update(socket, :goal_picks, &(&1 + 1))}
  end

  def handle_event("describe_change", %{"describe" => %{"text" => text}}, socket)
      when is_binary(text),
      do: {:noreply, assign_describe(socket, text, nil)}

  def handle_event("describe_change", _params, socket), do: {:noreply, socket}

  def handle_event("interpret_goal", %{"describe" => %{"text" => text}}, socket)
      when is_binary(text),
      do: {:noreply, interpret_goal(socket, text)}

  def handle_event("interpret_goal", _params, socket), do: {:noreply, socket}

  def handle_event("next", params, socket) do
    socket = socket |> put_params(params) |> put_goal(params)
    {:noreply, push_patch(socket, to: step_path(next_step(socket.assigns.step)))}
  end

  def handle_event("build", params, socket),
    do: {:noreply, socket |> put_params(params) |> build_path()}

  def handle_event("save_skills", params, socket),
    do: {:noreply, socket |> put_params(params) |> save_fields(@skills_fields, &replan/1)}

  def handle_event("save_availability", params, socket) do
    on_saved = &put_flash(&1, :info, "Saved.")
    {:noreply, socket |> put_params(params) |> save_fields(@availability_fields, on_saved)}
  end

  def handle_event("save_goal", params, socket),
    do: {:noreply, socket |> put_goal(params) |> save_goal()}

  @impl true
  def handle_async(:interpret, {:ok, {:ok, %Result{} = result}}, socket),
    do: {:noreply, put_proposal(socket, result)}

  def handle_async(:interpret, {:ok, {:error, _reason}}, socket),
    do: {:noreply, socket |> assign(proposal: nil) |> unpick_proposal()}

  # A crashed task (a coach bug) still gets the keyword reading.
  def handle_async(:interpret, {:exit, _reason}, socket) do
    %{current_scope: scope, proposal_text: text} = socket.assigns
    {:noreply, put_proposal(socket, Coach.interpret_goal_fallback(scope, text, :unavailable))}
  end

  @impl true
  def handle_info({:profile_changed, _user_id}, socket),
    do: {:noreply, socket |> reload_profile() |> assign_known_levels()}

  def handle_info({:path_changed, _path_id}, socket),
    do: {:noreply, socket |> assign_path_version() |> assign_known_levels()}

  ## State

  defp assign_profile(socket, profile) do
    assign(socket,
      profile: profile,
      mode: if(profile, do: :edit, else: :create),
      saved_goal_key: goal_key(profile),
      names: PlanText.names(Profiles.graph(socket.assigns.current_scope))
    )
  end

  defp reload_profile(socket) do
    profile = Profiles.get_profile(socket.assigns.current_scope)
    socket |> assign_profile(profile) |> assign_form(socket.assigns.params) |> sync_proposal()
  end

  defp assign_form(socket, params) do
    scope = socket.assigns.current_scope

    changeset =
      Profiles.change_profile(scope, socket.assigns.profile || %Profile{skills: []}, params)

    assign(socket,
      params: params,
      form: to_form(changeset, action: :validate),
      changed: Map.keys(changeset.changes)
    )
  end

  defp assign_goal(socket, key),
    do: assign(socket, goal_key: key, goal_form: to_form(%{"goal" => key}))

  defp assign_describe(socket, text, error) do
    errors = if error, do: [text: {error, []}], else: []
    assign(socket, describe_form: to_form(%{"text" => text}, as: :describe, errors: errors))
  end

  defp assign_search(socket, query) do
    results = PlanText.search_skills(socket.assigns.names, query, picked(socket))
    assign(socket, query: query, results: results, search_form: to_form(%{"q" => query}))
  end

  defp assign_path_version(socket) do
    version =
      case Paths.list_versions(socket.assigns.current_scope) do
        [latest | _] -> latest.version
        [] -> nil
      end

    assign(socket, path_version: version)
  end

  # In edit mode, what the learner knows as saving the goal will plan it: the
  # saved levels raised by the steps already done on the path. Without a
  # profile there is no path, and the skills step's answers are all there is.
  defp assign_known_levels(%{assigns: %{mode: :edit, current_scope: scope}} = socket),
    do: assign(socket, known_levels: Paths.known_levels(scope))

  defp assign_known_levels(socket), do: assign(socket, known_levels: nil)

  defp initial_params(nil), do: @new_params

  defp initial_params(%Profile{} = profile) do
    %{
      "display_name" => profile.display_name,
      "experience_years" => profile.experience_years,
      "weekly_minutes" => profile.weekly_minutes,
      "session_minutes" => profile.session_minutes,
      "study_days" => profile.study_days,
      "pace" => Atom.to_string(profile.pace),
      "deadline" => profile.deadline,
      "skills" =>
        Enum.map(profile.skills, fn s ->
          %{"skill_key" => s.skill_key, "level" => s.level, "years" => s.years}
        end)
    }
  end

  # A skill map is never a template, whatever its title.
  defp goal_key(%Profile{active_goal: %Goal{source: :pack}}), do: nil

  defp goal_key(%Profile{active_goal: %{title: title}}),
    do: Enum.find_value(Catalog.dev().goal_templates, &(&1.title == title && &1.key))

  defp goal_key(_profile), do: nil

  defp picked(socket), do: Enum.map(socket.assigns.params["skills"], & &1["skill_key"])

  ## Params (untrusted)

  defp put_params(socket, %{"profile" => attrs}) when is_map(attrs) do
    params = socket.assigns.params

    fields = attrs |> Map.take(@scalar_fields) |> drop_blank_days()
    skills = merge_skills(params["skills"], attrs["skills"])

    assign_form(socket, params |> Map.merge(fields) |> Map.put("skills", skills))
  end

  defp put_params(socket, _params), do: socket

  # The day picker posts a hidden "" so that no days at all still submits.
  defp drop_blank_days(%{"study_days" => days} = fields) when is_list(days),
    do: %{fields | "study_days" => Enum.reject(days, &(&1 == ""))}

  defp drop_blank_days(fields), do: fields

  # The form only edits the level and years of picked skills, matched by key;
  # skills are added and removed by their own events.
  defp merge_skills(skills, rows) when is_map(rows) do
    edits =
      for {_index, %{"skill_key" => key} = row} <- rows,
          into: %{},
          do: {key, Map.take(row, ["level", "years"])}

    Enum.map(skills, &Map.merge(&1, Map.get(edits, &1["skill_key"], %{})))
  end

  defp merge_skills(skills, _rows), do: skills

  # A proposal that is the saved goal has no radio, so it can't be picked.
  defp put_goal(%{assigns: %{proposal_saved?: true}} = socket, %{"goal" => "proposal"}),
    do: socket

  defp put_goal(socket, %{"goal" => "proposal"}) do
    case socket.assigns.proposal do
      %Result{value: value} when not is_nil(value) ->
        socket |> assign_goal(nil) |> assign(proposal_picked?: true, goal_error?: false)

      _none ->
        socket
    end
  end

  defp put_goal(socket, %{"goal" => key}) when is_binary(key) do
    case Catalog.goal_template(Catalog.dev(), key) do
      {:ok, _template} ->
        socket |> assign_goal(key) |> assign(proposal_picked?: false, goal_error?: false)

      :error ->
        socket
    end
  end

  defp put_goal(socket, _params), do: socket

  ## Describing a goal

  # Bad text gets an inline error and no call; a submit while a call runs is
  # ignored, so one press makes one call.
  defp interpret_goal(%{assigns: %{proposal: :loading}} = socket, _text), do: socket

  defp interpret_goal(socket, text) do
    case Coach.check_goal_text(text) do
      {:ok, text} ->
        scope = socket.assigns.current_scope

        socket
        |> assign(proposal: :loading, proposal_text: text, asked_at: socket.assigns.goal_picks)
        |> unpick_proposal()
        |> assign_describe(text, nil)
        |> start_async(:interpret, fn -> Coach.interpret_goal(scope, text) end,
          supervisor: Uform.TaskSupervisor
        )

      {:error, reason} ->
        socket
        |> assign(proposal: nil)
        |> unpick_proposal()
        |> assign_describe(text, describe_error(reason))
        |> push_event("focus", %{to: "#goal-text"})
    end
  end

  defp describe_error(:blank), do: "Say a little more: a role, a project or a stack."
  defp describe_error(:too_long), do: "Keep it under 500 characters."

  # The answer arrives preselected when it has skills and the learner hasn't
  # picked another goal since asking; otherwise their choice stands. An
  # answer that is the saved template (the learner described the goal they
  # have) picks the saved goal instead, so the step has nothing unsaved.
  defp put_proposal(socket, %Result{value: nil} = result),
    do: socket |> assign(proposal: result) |> unpick_proposal() |> sync_proposal()

  defp put_proposal(%{assigns: %{goal_picks: picks, asked_at: asked}} = socket, result)
       when picks != asked,
       do: socket |> assign(proposal: result) |> sync_proposal()

  defp put_proposal(socket, %Result{} = result) do
    socket = socket |> assign(proposal: result, goal_error?: false) |> sync_proposal()

    {picked?, goal} =
      if socket.assigns.proposal_saved?,
        do: {false, socket.assigns.saved_goal_key},
        else: {true, nil}

    socket |> assign(proposal_picked?: picked?) |> assign_goal(goal)
  end

  # Whether the proposal is the saved goal, kept with the pick whenever either
  # changes: a proposal that is (or, saved from another tab, becomes) the
  # saved goal can't stay picked, so the saved goal is the pick again.
  defp sync_proposal(%{assigns: assigns} = socket) do
    saved? = saved_goal?(assigns.proposal, assigns.profile, assigns.saved_goal_key)
    socket = assign(socket, proposal_saved?: saved?)

    if saved? and assigns.proposal_picked?, do: unpick_proposal(socket), else: socket
  end

  # Whether a reading is the saved goal: the saved goal is a template (not an
  # adopted reading that only shares its title) and the reading is that
  # template itself.
  defp saved_goal?(
         %Result{value: %GoalInterpretation{} = reading},
         %Profile{active_goal: %Goal{source: :template}},
         key
       )
       when is_binary(key) do
    case Catalog.goal_template(Catalog.dev(), key) do
      {:ok, template} -> GoalInterpretation.matches_template?(reading, template)
      :error -> false
    end
  end

  defp saved_goal?(_proposal, _profile, _key), do: false

  # The proposal that was picked is gone (asked again, nothing matched, the
  # call failed): unless the learner picked a template since, the saved goal
  # is the pick again, so the step has nothing unsaved and Save rests.
  defp unpick_proposal(%{assigns: %{goal_key: nil, saved_goal_key: saved}} = socket),
    do: socket |> assign(proposal_picked?: false) |> assign_goal(saved)

  defp unpick_proposal(socket), do: assign(socket, proposal_picked?: false)

  # The proposal is spent once saved: the saved goal is the one picked now.
  defp clear_proposal(socket) do
    socket
    |> assign(
      proposal: nil,
      proposal_text: "",
      proposal_picked?: false,
      proposal_saved?: false,
      goal_picks: 0,
      asked_at: 0
    )
    |> assign_describe("", nil)
    |> assign_goal(socket.assigns.saved_goal_key)
  end

  defp set_goal(%{assigns: %{proposal_picked?: true}} = socket) do
    %{current_scope: scope, proposal: result, proposal_text: text} = socket.assigns
    Coach.adopt_goal(scope, result, text)
  end

  defp set_goal(socket) do
    %{current_scope: scope, goal_key: key} = socket.assigns
    Profiles.set_goal_from_template(scope, key)
  end

  defp add_skill(socket, key) do
    params = socket.assigns.params

    cond do
      key in picked(socket) ->
        socket

      Map.has_key?(socket.assigns.names, key) ->
        skill = %{"skill_key" => key, "level" => 2, "years" => 1}

        # Focus stays in the search box (the client won't overwrite a focused
        # input), so the query stays too and the results drop the new skill.
        socket
        |> assign_form(%{params | "skills" => params["skills"] ++ [skill]})
        |> assign_search(socket.assigns.query)

      true ->
        put_flash(socket, :error, "That skill isn't in the catalog.")
    end
  end

  defp remove_skill(socket, key) do
    params = socket.assigns.params
    keys = picked(socket)
    skills = Enum.reject(params["skills"], &(&1["skill_key"] == key))

    socket
    |> assign_form(%{params | "skills" => skills})
    |> assign_search(socket.assigns.query)
    |> focus_after_remove(keys, key)
  end

  # The removed row took its remove button: focus the next row's (or, after
  # the last row, the one before), else the search.
  defp focus_after_remove(socket, keys, key) do
    case Enum.split_while(keys, &(&1 != key)) do
      {_before, [^key, next | _]} ->
        push_event(socket, "focus", %{to: "#remove-skill-#{next}"})

      {[_ | _] = before, [^key]} ->
        push_event(socket, "focus", %{to: "#remove-skill-#{List.last(before)}"})

      {[], [^key]} ->
        push_event(socket, "focus", %{to: "#skill-search"})

      {_keys, []} ->
        socket
    end
  end

  ## Saving

  # Create mode: validate everything first, so a bad answer saves nothing.
  defp build_path(socket) do
    %{current_scope: scope, params: params} = socket.assigns
    changeset = Profiles.change_profile(scope, %Profile{skills: []}, params)

    cond do
      not changeset.valid? ->
        socket |> assign(focus_invalid?: true) |> push_patch(to: step_path(error_step(changeset)))

      is_nil(socket.assigns.goal_key) and not socket.assigns.proposal_picked? ->
        socket
        |> assign(goal_error?: true, focus_invalid?: true)
        |> push_patch(to: step_path(:goal))

      true ->
        create_path(socket)
    end
  end

  defp create_path(socket) do
    %{current_scope: scope, params: params, today: today} = socket.assigns

    with {:ok, _profile} <- Profiles.save_profile(scope, params),
         {:ok, _goal} <- set_goal(socket),
         {:ok, _path} <- Paths.generate(scope, today) do
      push_navigate(socket, to: ~p"/path")
    else
      {:error, %Ecto.Changeset{data: %Profile{}} = changeset} ->
        socket |> assign(focus_invalid?: true) |> push_patch(to: step_path(error_step(changeset)))

      {:error, _reason} ->
        socket
        |> reload_profile()
        |> put_flash(
          :error,
          "Your profile is saved, but the path couldn't be planned. Save your goal to try again."
        )
        |> push_patch(to: step_path(:goal))
    end
  end

  defp error_step(changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, & &1)

    if Enum.any?([:display_name, :experience_years, :skills], &Map.has_key?(errors, &1)),
      do: :skills,
      else: :availability
  end

  # Edit mode: each step saves only its own fields.
  defp save_fields(socket, fields, on_saved) do
    %{current_scope: scope, params: params} = socket.assigns

    case Profiles.save_profile(scope, Map.take(params, fields)) do
      {:ok, _profile} ->
        socket |> reload_profile() |> on_saved.() |> focus_after_save()

      {:error, _changeset} ->
        socket
        |> put_flash(:error, "Not saved. Fix the fields marked below.")
        |> focus_first_invalid()
    end
  end

  defp save_goal(%{assigns: %{proposal_picked?: true}} = socket) do
    case set_goal(socket) do
      {:ok, _goal} ->
        socket |> reload_profile() |> clear_proposal() |> replan() |> focus_after_save()

      {:error, _reason} ->
        put_flash(socket, :error, "Couldn't set that goal. Try describing it again.")
    end
  end

  # A saved goal that isn't a template (an adopted proposal) has no radio of
  # its own: with nothing else picked, Save keeps it and plans it.
  defp save_goal(%{assigns: %{goal_key: nil, profile: %Profile{active_goal: %Goal{}}}} = socket),
    do: socket |> replan() |> focus_after_save()

  defp save_goal(%{assigns: %{goal_key: nil}} = socket),
    do: socket |> assign(goal_error?: true) |> focus_first_invalid()

  # The same template keeps the goal (and any skills added to it) as it is.
  defp save_goal(%{assigns: %{goal_key: key, saved_goal_key: key}} = socket),
    do: socket |> replan() |> focus_after_save()

  defp save_goal(socket) do
    case set_goal(socket) do
      {:ok, _goal} ->
        socket |> reload_profile() |> replan() |> focus_after_save()

      {:error, _reason} ->
        put_flash(socket, :error, "Couldn't set that goal. Pick one from the list.")
    end
  end

  # Once saved, the save row's button goes disabled: if focus was on it,
  # the step's head takes it, and the page stays where it was.
  defp focus_after_save(socket) do
    push_event(socket, "focus", %{
      to: "##{socket.assigns.step}-title",
      if_lost: true,
      keep_scroll: true
    })
  end

  defp replan(socket) do
    %{current_scope: scope, today: today, path_version: before} = socket.assigns

    case Paths.generate(scope, today) do
      {:ok, path} ->
        socket
        |> assign(path_version: path.version)
        |> put_flash(:info, PlanText.replanned("Saved", before, path.version))

      {:error, :no_goal} ->
        put_flash(socket, :info, "Saved. Pick a goal to plan your path.")

      {:error, _reason} ->
        put_flash(socket, :error, "Saved, but the path couldn't be updated. Try again.")
    end
  end

  ## Steps

  defp parse_step("goal"), do: :goal
  defp parse_step("availability"), do: :availability
  defp parse_step(_step), do: :skills

  defp next_step(:skills), do: :goal
  defp next_step(_step), do: :availability

  defp step_path(step), do: ~p"/profile?#{[step: step]}"

  # Edit mode: whether the current step's answers differ from the saved profile.
  defp unsaved?(%{loaded?: true, mode: :edit, step: :goal} = assigns),
    do: assigns.proposal_picked? or assigns.goal_key != assigns.saved_goal_key

  defp unsaved?(%{loaded?: true, mode: :edit, step: step, changed: changed}),
    do: Enum.any?(Map.fetch!(@changed_fields, step), &(&1 in changed))

  defp unsaved?(_assigns), do: false

  # Edit mode with no path yet (a build whose plan failed, or a path that was
  # never planned): saving the goal, even the same one, plans it, so the goal
  # step's Save stays live at rest. The "No path yet" empty state sends you here.
  defp replannable?(%{loaded?: true, mode: :edit, step: :goal, path_version: nil}), do: true
  defp replannable?(_assigns), do: false

  defp submit_event(:create, :availability), do: "build"
  defp submit_event(:create, _step), do: "next"
  defp submit_event(:edit, step), do: "save_#{step}"

  defp goal_groups do
    templates = Catalog.dev().goal_templates

    for {kind, label} <- @kinds,
        group = Enum.filter(templates, &(&1.kind == kind)),
        group != [],
        do: {label, group}
  end

  ## Rendering

  @impl true
  def render(assigns) do
    assigns = assign(assigns, unsaved?: unsaved?(assigns), replannable?: replannable?(assigns))

    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={:profile}>
      <.header>
        Your profile
        <:subtitle :if={@loaded?}>
          {if @mode == :create,
            do: "Three short steps, then uform plans your path.",
            else: "Changing your skills or goal updates your path."}
        </:subtitle>
        <:subtitle :if={!@loaded?}>
          <span class="skeleton inline-block h-4 w-72 max-w-full align-middle" aria-hidden="true" />
        </:subtitle>
        <:actions :if={@loaded? && @path_version}>
          <.button navigate={~p"/path"} id="see-path" size="sm">See your path</.button>
        </:actions>
      </.header>

      <.stepper step={@step} />

      <%= cond do %>
        <% !@loaded? -> %>
          <.profile_skeleton step={@step} />
        <% @step == :skills -> %>
          <.skills_step
            mode={@mode}
            form={@form}
            search_form={@search_form}
            query={@query}
            results={@results}
            names={@names}
            picked?={@params["skills"] != []}
            unsaved?={@unsaved?}
          />
        <% @step == :goal -> %>
          <.goal_step
            mode={@mode}
            goal_form={@goal_form}
            goal_key={@goal_key}
            goal_groups={@goal_groups}
            goal_error?={@goal_error?}
            current_goal={current_goal(@profile)}
            levels={@known_levels || answered_levels(@params)}
            describe_form={@describe_form}
            proposal={@proposal}
            proposal_picked?={@proposal_picked?}
            proposal_saved?={@proposal_saved?}
            names={@names}
            unsaved?={@unsaved?}
            replannable?={@replannable?}
          />
        <% @step == :availability -> %>
          <.availability_step mode={@mode} form={@form} unsaved?={@unsaved?} />
      <% end %>
    </Layouts.app>
    """
  end

  attr :step, :atom, required: true

  # The three steps as links, each with its number in tabular figures on
  # the path's step marker: the current one on the bright amber.
  defp stepper(assigns) do
    assigns = assign(assigns, :items, Enum.with_index(@steps, 1))

    ~H"""
    <nav aria-label="Profile steps" class="mb-8">
      <ol class="flex items-center gap-2">
        <li
          :for={{{id, label}, n} <- @items}
          class="flex min-w-0 flex-1 items-center gap-2 last:flex-none"
        >
          <.link
            patch={step_path(id)}
            id={"step-#{id}"}
            aria-current={@step == id && "step"}
            class={[
              "group flex shrink-0 items-center gap-2 rounded-control py-1 pr-1.5 text-sm font-medium max-sm:min-h-11",
              "text-ink-muted transition-[color] duration-(--motion-fast) ease-out-soft hover:text-ink",
              "aria-[current=step]:text-ink"
            ]}
          >
            <span class={[
              "flex size-7 items-center justify-center rounded-chip border text-sm font-medium tabular-nums",
              "border-line-strong transition-[background-color,border-color,color] duration-(--motion-fast) ease-out-soft",
              "group-aria-[current=step]:border-sun group-aria-[current=step]:bg-sun group-aria-[current=step]:text-sun-ink"
            ]}>
              {n}
            </span>
            {label}
          </.link>
          <span :if={n < length(@items)} class="h-px min-w-3 flex-1 bg-line" aria-hidden="true" />
        </li>
      </ol>
    </nav>
    """
  end

  attr :mode, :atom, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :search_form, Phoenix.HTML.Form, required: true
  attr :query, :string, required: true
  attr :results, :list, required: true
  attr :names, :map, required: true
  attr :picked?, :boolean, required: true
  attr :unsaved?, :boolean, default: false

  # Your skills as one surface: the search heads it, the skills you picked
  # are its rows, each with its level picker inline. The search and the
  # rows are two forms, so the surface is drawn in two parts.
  defp skills_step(assigns) do
    assigns = assign(assigns, :skill_columns, @skill_columns)

    ~H"""
    <div>
      <h2 id="skills-title" tabindex="-1" class="w-fit rounded-chip text-lg text-ink">
        Skills you have
      </h2>
      <p class="mt-1 text-sm text-ink-muted text-pretty">
        Add the ones you use and say how well you know them. uform skips what carries over.
      </p>

      <.form
        for={@search_form}
        id="skill-search-form"
        phx-change="search"
        phx-submit="add_first"
        class="mt-3 flow-root rounded-t-card border border-b-0 border-line bg-surface px-4 pt-4 sm:px-5"
      >
        <.input
          field={@search_form[:q]}
          id="skill-search"
          type="search"
          label="Find a skill"
          placeholder="Elixir, SQL, Docker"
          autocomplete="off"
          phx-debounce="200"
        />
        <ul :if={@results != []} id="skill-results" class="-mt-1 flex flex-wrap gap-1.5 pb-4">
          <li :for={{key, name} <- @results} class="max-w-full">
            <.button
              type="button"
              id={"add-skill-#{key}"}
              size="sm"
              aria-label={"Add #{name}"}
              phx-click={JS.push("add_skill", value: %{key: key}) |> JS.focus(to: "#skill-search")}
              class="max-w-full"
            >
              <.icon name="hero-plus-mini" class="size-4 shrink-0" />
              <span class="min-w-0 truncate">{name}</span>
            </.button>
          </li>
        </ul>
        <p
          :if={@results == [] && String.trim(@query) != ""}
          id="no-skill-match"
          role="status"
          class="-mt-1 pb-4 text-sm text-ink-muted wrap-break-word"
        >
          No skill matches “{String.trim(@query)}”.
        </p>
      </.form>

      <.form
        for={@form}
        id="skills-form"
        phx-change="validate"
        phx-submit={submit_event(@mode, :skills)}
        class="space-y-8"
      >
        <div class="rounded-b-card border border-t-0 border-line bg-surface">
          <%!-- From md each row is one line, so the columns get heads. --%>
          <div
            :if={@picked?}
            class={[
              @skill_columns,
              "hidden border-t border-line px-4 pt-3 text-sm text-ink-muted sm:px-5 md:grid"
            ]}
            aria-hidden="true"
          >
            <span>Skill</span>
            <span>Level</span>
            <span>Years</span>
          </div>
          <ul
            :if={@picked?}
            id="picked-skills"
            class="divide-y divide-line border-t border-line md:border-t-0"
          >
            <.inputs_for :let={sf} field={@form[:skills]} skip_hidden skip_persistent_id>
              <.skill_row form={sf} name={PlanText.skill_name(@names, sf[:skill_key].value)} />
            </.inputs_for>
          </ul>
          <div
            :if={!@picked?}
            id="no-skills"
            class="flex items-start gap-3 border-t border-line px-4 py-4 sm:px-5"
          >
            <.icon name="hero-squares-plus" class="mt-0.5 size-5 shrink-0 text-ink-faint" />
            <div class="min-w-0">
              <p class="text-ink">No skills yet</p>
              <p class="mt-0.5 text-sm text-ink-muted text-pretty">
                Search above and add the ones you use, even the ones you only know a little.
              </p>
            </div>
          </div>
        </div>

        <section id="about-you" aria-labelledby="about-you-title">
          <h2 id="about-you-title" class="text-lg text-ink">About you</h2>
          <.panel class="mt-3 px-4 pt-4 sm:px-5">
            <div class="grid gap-x-4 sm:grid-cols-2">
              <.input
                field={@form[:experience_years]}
                value={whole(@form[:experience_years].value)}
                id="experience-years"
                type="number"
                label="Years as a developer"
                hint="Estimates take it into account."
                min="0"
                step="any"
                inputmode="decimal"
              />
              <.input
                field={@form[:display_name]}
                id="display-name"
                label="Your name"
                hint="Optional."
                autocomplete="nickname"
              />
            </div>
          </.panel>
        </section>

        <.step_actions mode={@mode} step={:skills} unsaved?={@unsaved?} />
      </.form>
    </div>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :name, :string, required: true

  # A skill as a dense row: from md one line (the name, the compact level
  # picker, the years, the remove button) under the list's column heads; on
  # smaller screens the picker takes a second line. A years error runs under
  # the whole row, in words that say what to fix.
  defp skill_row(assigns) do
    assigns =
      assign(assigns,
        key: assigns.form[:skill_key].value,
        years_errors: years_errors(assigns.form[:years]),
        skill_columns: @skill_columns
      )

    ~H"""
    <li
      id={"skill-#{@key}"}
      class={[
        "grid grid-cols-[minmax(0,1fr)_auto_auto] items-center gap-x-3 px-4 py-3 sm:px-5 md:py-2.5",
        @skill_columns
      ]}
    >
      <input type="hidden" name={@form[:skill_key].name} value={@key} />
      <h3 class="col-start-1 row-start-1 min-w-0 text-base text-ink">{@name}</h3>
      <div class="col-start-1 col-end-4 row-start-2 mt-2.5 md:col-start-2 md:col-end-3 md:row-start-1 md:mt-0">
        <.level_picker
          id={"level-#{@key}"}
          field={@form[:level]}
          label={"How well you know #{@name}"}
          size="compact"
        />
      </div>
      <div class="col-start-2 row-start-1 flex items-center gap-2 md:col-start-3">
        <label for={"years-#{@key}"} class="text-sm text-ink-muted md:sr-only">Years</label>
        <%!-- 32 px from md, level with the picker's chips on the one line --%>
        <div class="w-16 [&>div]:mb-0 md:[&_input]:h-8">
          <.input
            field={@form[:years]}
            value={whole(@form[:years].value)}
            id={"years-#{@key}"}
            type="number"
            aria-label={"Years using #{@name}"}
            min="0"
            step="any"
            inputmode="decimal"
            inline_errors={false}
          />
        </div>
      </div>
      <div class="col-start-3 row-start-1 flex justify-end md:col-start-4">
        <.remove_button
          id={"remove-skill-#{@key}"}
          label={"Remove #{@name}"}
          phx-click="remove_skill"
          phx-value-key={@key}
        />
      </div>
      <div :if={@years_errors != []} class="col-start-1 col-end-4 row-start-3 md:col-end-5">
        <.error
          :for={{msg, i} <- Enum.with_index(@years_errors)}
          id={CoreComponents.error_id("years-#{@key}", i)}
        >
          {msg}
        </.error>
      </div>
    </li>
    """
  end

  # The years field's errors once used, in the changeset's words, which say
  # what to fix ("Years can't be negative.").
  defp years_errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &translate_error/1),
      else: []
  end

  # The active goal's title, whether it came from a template, the AI or typed words.
  defp current_goal(%Profile{active_goal: %{title: title}}), do: title
  defp current_goal(_profile), do: nil

  # The learner's own levels by skill key, from the answers on the skills
  # step: the goal preview's in create mode (`@known_levels` in edit mode).
  defp answered_levels(params) do
    for %{"skill_key" => key, "level" => level} <- params["skills"],
        {level, ""} <- [Integer.parse(to_string(level))],
        into: %{},
        do: {key, level}
  end

  attr :mode, :atom, required: true
  attr :goal_form, Phoenix.HTML.Form, required: true
  attr :goal_key, :string, default: nil
  attr :goal_groups, :list, required: true
  attr :goal_error?, :boolean, required: true
  attr :current_goal, :string, default: nil
  attr :levels, :map, default: %{}
  attr :describe_form, Phoenix.HTML.Form, required: true
  attr :proposal, :any, default: nil, doc: "nil, :loading or a `Uform.Coach.Result`"
  attr :proposal_picked?, :boolean, default: false
  attr :proposal_saved?, :boolean, default: false
  attr :names, :map, required: true
  attr :unsaved?, :boolean, default: false
  attr :replannable?, :boolean, default: false

  # The head, the describe form, then the goals as rows of one surface per
  # kind, each a radio with its skill count in tabular figures; the chosen
  # row takes the bright-amber tint. The coach's proposal is the first row
  # of the goal form, so it is one more choice in the same radio group.
  # Under the describe form, a link to a skill map for a field outside
  # software (`/domain`), once there is a profile to plan it on.
  defp goal_step(assigns) do
    ~H"""
    <div class="space-y-8">
      <div>
        <h2 id="goal-title" tabindex="-1" class="w-fit rounded-chip text-lg text-ink">Your goal</h2>
        <p class="mt-1 text-sm text-ink-muted text-pretty">
          Describe it in your own words, or pick one below.
        </p>
        <div :if={@goal_error?} id="goal-error" role="alert">
          <.error id="goal-error-message">Pick a goal to continue.</.error>
        </div>
        <p
          :if={@current_goal}
          id="current-goal"
          class="mt-3 rounded-card bg-sunk px-4 py-3 text-sm text-ink-muted wrap-break-word"
        >
          Your goal now is <span class="font-medium text-ink">{@current_goal}</span>.
          Saving a new goal replaces it.
        </p>
      </div>

      <div>
        <.form
          for={@describe_form}
          id="describe-goal-form"
          phx-change="describe_change"
          phx-submit="interpret_goal"
          class="max-w-xl"
        >
          <.input
            field={@describe_form[:text]}
            id="goal-text"
            type="textarea"
            label="Describe your goal"
            hint="A role, a project or a stack, in your own words."
            rows="2"
            class={CoreComponents.control_class("h-auto py-2.5")}
          />
          <.button
            type="submit"
            id="interpret-goal"
            aria-busy={to_string(@proposal == :loading)}
            data-busy-server
            class={@proposal == :loading && "cursor-progress"}
          >
            <.icon
              :if={@proposal == :loading}
              name="hero-arrow-path-mini"
              class="size-4 shrink-0 motion-safe:animate-spin"
            /> Find the skills
          </.button>
        </.form>
        <p :if={@mode == :edit} id="another-field" class="mt-4 text-sm text-ink-muted text-pretty">
          Learning a field outside software?
          <.text_link id="plan-another-field" navigate={~p"/domain"}>Draft a skill map</.text_link>
        </p>
      </div>

      <.form
        for={@goal_form}
        id="goal-form"
        phx-change="pick_goal"
        phx-submit={submit_event(@mode, :goal)}
        class="space-y-8"
      >
        <div id="goal-proposal-live" aria-live="polite">
          <.goal_proposal
            :if={@proposal}
            mode={@mode}
            proposal={@proposal}
            picked?={@proposal_picked?}
            saved?={@proposal_saved?}
            names={@names}
            levels={@levels}
            field_name={@goal_form[:goal].name}
          />
        </div>

        <fieldset :for={{label, templates} <- @goal_groups}>
          <legend class="text-base font-medium text-ink">{label}</legend>
          <div class="mt-2 divide-y divide-line overflow-hidden rounded-card border border-line bg-surface">
            <label
              :for={template <- templates}
              for={"goal-#{template.key}"}
              class={[
                "group flex min-h-12 cursor-pointer items-center gap-3 px-4 py-3 sm:px-5",
                "transition-[background-color] duration-(--motion-fast) ease-out-soft",
                "hover:bg-sunk has-checked:bg-sun-soft"
              ]}
            >
              <input
                type="radio"
                id={"goal-#{template.key}"}
                name={@goal_form[:goal].name}
                value={template.key}
                checked={@goal_key == template.key}
                aria-invalid={@goal_error? && "true"}
                aria-describedby={@goal_error? && "goal-error-message"}
                class="size-4 shrink-0 cursor-pointer accent-(--color-primary)"
              />
              <span class="min-w-0 flex-1 text-ink group-has-checked:text-sun-soft-ink">
                {template.title}
              </span>
              <span class="shrink-0 text-sm text-ink-muted group-has-checked:text-sun-soft-ink">
                <.reading text={to_string(length(template.targets))} />
                {Format.noun(length(template.targets), "skill")}
              </span>
            </label>
          </div>
        </fieldset>

        <.step_actions mode={@mode} step={:goal} unsaved?={@unsaved?} replannable?={@replannable?} />
      </.form>
    </div>
    """
  end

  attr :mode, :atom, required: true
  attr :proposal, :any, required: true
  attr :picked?, :boolean, required: true
  attr :saved?, :boolean, default: false
  attr :names, :map, required: true
  attr :levels, :map, default: %{}
  attr :field_name, :string, required: true

  @kind_names %{role: "Role", project: "Project", stack: "Stack"}

  # What the coach made of the words: loading, a goal with its skills (the
  # AI's or the keyword match), the goal already saved, or "No match" with
  # nothing to choose.
  defp goal_proposal(%{proposal: :loading} = assigns) do
    ~H"""
    <div id="goal-proposal" class="rounded-card bg-ai-soft text-ai-soft-ink">
      <div class="flex min-h-12 flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3 sm:px-5">
        <.ai_badge status={:loading} label="Reading your goal" />
        <div class="skeleton skeleton-on-tint h-4 w-full sm:w-40" />
        <div class="skeleton skeleton-on-tint h-4 w-24 sm:hidden" />
      </div>
      <div class="space-y-4 px-4 pt-1 pb-5 sm:px-5" aria-hidden="true">
        <div :for={_ <- 1..5} data-skeleton="row">
          <div class="skeleton skeleton-on-tint h-4 w-44 max-w-full" />
          <div class="skeleton skeleton-on-tint mt-2 h-3.5 w-64 max-w-full" />
        </div>
      </div>
    </div>
    """
  end

  defp goal_proposal(%{proposal: %Result{value: nil}} = assigns) do
    ~H"""
    <div id="goal-proposal" class="rounded-card bg-ai-soft p-4 text-ai-soft-ink sm:p-5">
      <.ai_badge status={:fallback} label="No match" reason={CoachText.reason(@proposal.reason)} />
      <p class="mt-3 text-sm text-pretty">
        uform couldn't match that to the catalog. Try other words, or pick a goal below.
      </p>
    </div>
    """
  end

  # The saved goal's own template: nothing to pick, so no radio; the badge
  # still says where the reading came from.
  defp goal_proposal(%{saved?: true} = assigns) do
    ~H"""
    <div id="goal-proposal" class="rounded-card bg-ai-soft p-4 text-ai-soft-ink sm:p-5">
      <.proposal_badge proposal={@proposal} />
      <p id="proposal-saved" class="mt-3 text-sm text-pretty">
        <span class="font-medium">{@proposal.value.title}</span> is already your goal.
      </p>
    </div>
    """
  end

  defp goal_proposal(%{proposal: %Result{value: value}} = assigns) do
    rows =
      Enum.map(value.skills, fn skill ->
        current = Map.get(assigns.levels, skill.key, 0)
        {skill, current, current >= skill.target_level}
      end)

    to_learn = Enum.count(rows, fn {_skill, _current, known?} -> not known? end)
    keywords? = assigns.proposal.status == :fallback

    assigns =
      assign(assigns,
        value: value,
        rows: rows,
        to_learn: to_learn,
        known: length(rows) - to_learn,
        keywords?: keywords?,
        kind: Map.fetch!(@kind_names, value.kind),
        matched: keywords? && keyword_source(value)
      )

    ~H"""
    <div id="goal-proposal" class="overflow-hidden rounded-card bg-ai-soft text-ai-soft-ink">
      <label
        for="goal-proposal-option"
        class={[
          "flex min-h-12 cursor-pointer flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3 sm:px-5",
          "transition-[background-color] duration-(--motion-fast) ease-out-soft",
          "has-checked:bg-sun-soft has-checked:text-sun-soft-ink"
        ]}
      >
        <input
          type="radio"
          id="goal-proposal-option"
          name={@field_name}
          value="proposal"
          checked={@picked?}
          class="size-4 shrink-0 cursor-pointer accent-(--color-primary)"
        />
        <span class="min-w-0 flex-1 font-medium wrap-break-word">Use this goal: {@value.title}</span>
        <span class="text-sm">{@kind}</span>
        <.proposal_badge proposal={@proposal} />
      </label>
      <div class="px-4 pt-3 pb-4 sm:px-5">
        <p :if={@matched} id="proposal-matched" class="text-sm text-pretty wrap-break-word">
          {@matched}
        </p>
        <p id="proposal-count" class={["text-sm", @matched && "mt-1"]}>
          {@to_learn} to learn<span :if={@known > 0}>, {@known} you already know</span>.
        </p>
        <ul class="mt-3 divide-y divide-current/15 border-t border-current/15">
          <li
            :for={{skill, current, known?} <- @rows}
            id={"proposal-skill-#{skill.key}"}
            data-known={to_string(known?)}
            class={["py-2.5 text-sm", known? && "text-ink-muted"]}
          >
            <p class="flex flex-wrap items-baseline gap-x-2">
              <span class="font-medium">{Map.get(@names, skill.key, skill.key)}</span>
              <%= if known? do %>
                <span>already {Format.level_name(current)}</span>
              <% else %>
                <span>
                  {Format.level_name(current)}
                  <.icon name="hero-arrow-long-right-mini" class="size-4 align-text-bottom" />
                  <span class="sr-only">to</span>
                  {Format.level_name(skill.target_level)}
                </span>
              <% end %>
            </p>
            <p :if={!@keywords? and skill.why not in [nil, ""]} class="mt-0.5 text-pretty">
              {skill.why}
            </p>
          </li>
        </ul>
        <p
          :if={@value.unknown_terms != []}
          id="proposal-unknown"
          class="mt-3 text-sm text-pretty wrap-break-word"
        >
          Not in the catalog: {unknown_terms(@value.unknown_terms)}.
          <%= if @mode == :edit do %>
            Add them on <.link navigate={~p"/gaps"} class="underline">Gaps</.link> as your own skills.
          <% else %>
            Add them on Gaps after you build your path.
          <% end %>
        </p>
      </div>
    </div>
    """
  end

  attr :proposal, Result, required: true

  # Where a reading came from: the AI, or the keyword match with why the AI
  # gave none.
  defp proposal_badge(assigns) do
    ~H"""
    <%= if @proposal.status == :ai do %>
      <.ai_badge status={:ai} />
    <% else %>
      <.ai_badge
        status={:fallback}
        label="Matched by keywords"
        reason={@proposal.reason && CoachText.reason(@proposal.reason)}
      />
    <% end %>
    """
  end

  # Said once in the head instead of on every row.
  defp keyword_source(%{title: title}) do
    if Enum.any?(Catalog.dev().goal_templates, &(&1.title == title)),
      do: "Matched the template #{title}.",
      else: "Matched the skills named in your goal."
  end

  defp unknown_terms([term]), do: term

  defp unknown_terms(terms) do
    {init, [last]} = Enum.split(terms, -1)
    Enum.join(init, ", ") <> " and " <> last
  end

  attr :mode, :atom, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :unsaved?, :boolean, default: false

  defp availability_step(assigns) do
    ~H"""
    <.form
      for={@form}
      id="availability-form"
      phx-change="validate"
      phx-submit={submit_event(@mode, :availability)}
      class="space-y-8"
    >
      <section id="your-week" aria-labelledby="availability-title">
        <h2 id="availability-title" tabindex="-1" class="w-fit rounded-chip text-lg text-ink">
          Your week
        </h2>
        <p class="mt-1 text-sm text-ink-muted text-pretty">
          uform fits short sessions into the time you have.
        </p>
        <.panel class="mt-3 px-4 pt-4 sm:px-5">
          <div class="grid gap-x-4 sm:grid-cols-2">
            <.input
              field={@form[:weekly_minutes]}
              id="weekly-minutes"
              type="select"
              label="Time per week"
              options={minute_options(:weekly, @form[:weekly_minutes].value)}
            />
            <.input
              field={@form[:session_minutes]}
              id="session-minutes"
              type="select"
              label="Session length"
              options={minute_options(:session, @form[:session_minutes].value)}
            />
          </div>
          <.field
            label="Study days"
            hint="Your weekly time is spread across these days."
            class="mb-4"
          >
            <.day_picker id="study-days" field={@form[:study_days]} />
          </.field>
          <div class="grid gap-x-4 sm:grid-cols-2">
            <.input
              field={@form[:pace]}
              id="pace"
              type="select"
              label="Pace"
              hint="Change it any time."
              options={Enum.map([:sprint, :steady, :gentle], &{Format.pace(&1), Atom.to_string(&1)})}
            />
            <.input
              field={@form[:deadline]}
              id="deadline"
              type="date"
              label="Deadline"
              hint="Optional."
            />
          </div>
        </.panel>
      </section>

      <.step_actions mode={@mode} step={:availability} unsaved?={@unsaved?} />
    </.form>
    """
  end

  # A stored 6.0 shows as "6" in a number input; 6.5 stays.
  defp whole(n) when is_float(n) and round(n) == n, do: round(n)
  defp whole(n), do: n

  defp minute_options(:weekly, value), do: minute_options(@weekly_minutes, value)
  defp minute_options(:session, value), do: minute_options(@session_minutes, value)

  # The stored value stays selectable even when it isn't one of the choices.
  defp minute_options(choices, value) when is_list(choices) do
    choices =
      case Integer.parse(to_string(value)) do
        {n, ""} when n > 0 -> Enum.sort(Enum.uniq([n | choices]))
        _ -> choices
      end

    Enum.map(choices, &{Format.duration(&1), &1})
  end

  attr :mode, :atom, required: true
  attr :step, :atom, required: true
  attr :unsaved?, :boolean, default: false
  attr :replannable?, :boolean, default: false

  # Edit mode: one save row at the form's end, the same element whatever its
  # state. At rest there is nothing to save, so Save is quiet and disabled
  # with the reason beside it (with no path yet it stays live, since saving
  # the goal plans it). With unsaved answers the row itself turns into the
  # bar: it sticks to the bottom (above the tab bar on phones) while the
  # form's end is out of view, says so, and Save turns primary; the bar's
  # padding sits in negative margins, so Save never moves and the form never
  # jumps. The line is a status region in both states, so the change is
  # announced. After a save the button goes disabled, so focus can't stay on
  # it, and the step's head takes focus instead (`focus_after_save/1`).
  defp step_actions(%{mode: :edit} = assigns) do
    assigns = assign(assigns, :can_save?, assigns.unsaved? or assigns.replannable?)

    ~H"""
    <div
      id={"save-row-#{@step}"}
      data-unsaved={@unsaved?}
      class={[
        "flex items-center gap-3",
        if(@unsaved?,
          do: [
            "sticky bottom-[calc(4.25rem+env(safe-area-inset-bottom))] z-30 shell:bottom-4",
            "-m-2 justify-between rounded-card bg-surface py-2 pr-2 pl-4 shadow-float"
          ],
          else: "justify-end"
        )
      ]}
    >
      <p
        role="status"
        class={["text-sm", if(@unsaved?, do: "font-medium text-ink", else: "text-ink-muted")]}
      >
        <%= cond do %>
          <% @unsaved? -> %>
            Unsaved changes
          <% @replannable? -> %>
            Save to plan your path.
          <% true -> %>
            No unsaved changes.
        <% end %>
      </p>
      <.button
        type="submit"
        variant={if @unsaved?, do: "primary", else: "secondary"}
        id={"save-#{@step}"}
        disabled={!@can_save?}
        phx-disable-with="Saving…"
      >
        Save
      </.button>
    </div>
    """
  end

  defp step_actions(assigns) do
    ~H"""
    <div class="flex flex-col-reverse gap-2 sm:flex-row sm:items-center sm:justify-between">
      <.button
        :if={@step != :skills}
        patch={step_path(if @step == :goal, do: :skills, else: :goal)}
        id="back-step"
        variant="ghost"
        class="w-full sm:w-auto"
      >
        Back
      </.button>
      <span :if={@step == :skills} class="hidden sm:block" />
      <.button
        :if={@step != :availability}
        type="submit"
        variant="primary"
        id="next-step"
        class="w-full sm:w-auto"
      >
        Next
      </.button>
      <.button
        :if={@step == :availability}
        type="submit"
        variant="primary"
        id="build-path"
        phx-disable-with="Building your path…"
        class="w-full sm:w-auto"
      >
        Build my path
      </.button>
    </div>
    """
  end

  attr :step, :atom, required: true

  # The step's shape while the socket connects, so nothing jumps when it
  # arrives: the skills surface, the goal rows, or the week's panel. Each
  # shape's root names itself (`data-shape`), so a test can tell which one
  # drew.
  defp profile_skeleton(assigns) do
    ~H"""
    <div
      id="profile-loading"
      role="status"
      aria-label="Loading your profile"
      aria-busy="true"
      data-step={@step}
    >
      <div class="skeleton h-5 w-36" />
      <div class="skeleton mt-2 h-3.5 w-80 max-w-full" />
      <%= case @step do %>
        <% :skills -> %>
          <div data-shape="skills" class="mt-3 rounded-card border border-line bg-surface">
            <div class="px-4 py-4 sm:px-5">
              <div class="skeleton h-3.5 w-20" />
              <div class="skeleton mt-2.5 h-10 w-full max-sm:h-11" />
            </div>
            <div class="divide-y divide-line border-t border-line">
              <div :for={_ <- 1..4} class="flex flex-wrap items-center gap-3 px-4 py-3 sm:px-5">
                <div class="skeleton h-4 w-28" />
                <div class="skeleton order-last h-8 w-full max-sm:h-11 md:order-none md:ml-auto md:w-72" />
                <div class="skeleton ml-auto h-10 w-24 max-sm:h-11 md:ml-0 md:w-16" />
              </div>
            </div>
          </div>
        <% :goal -> %>
          <div class="skeleton mt-8 h-4 w-16" />
          <div
            data-shape="goal"
            class="mt-2 divide-y divide-line rounded-card border border-line bg-surface"
          >
            <div :for={_ <- 1..6} class="flex items-center gap-3 px-4 py-3.5 sm:px-5">
              <div class="skeleton size-4 shrink-0 rounded-full" />
              <div class="skeleton h-4 w-56 max-w-full" />
              <div class="skeleton ml-auto h-3.5 w-14" />
            </div>
          </div>
        <% :availability -> %>
          <div
            data-shape="availability"
            class="mt-3 rounded-card border border-line bg-surface px-4 py-4 sm:px-5"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <div :for={_ <- 1..2}>
                <div class="skeleton h-3.5 w-24" />
                <div class="skeleton mt-2 h-10 w-full max-sm:h-11" />
              </div>
            </div>
            <div class="skeleton mt-5 h-3.5 w-20" />
            <div class="mt-3 grid grid-cols-7 gap-1 sm:max-w-md sm:gap-1.5">
              <div :for={_ <- 1..7} class="skeleton h-10 max-sm:h-11" />
            </div>
            <div class="mt-5 grid gap-4 sm:grid-cols-2">
              <div :for={_ <- 1..2}>
                <div class="skeleton h-3.5 w-24" />
                <div class="skeleton mt-2 h-10 w-full max-sm:h-11" />
              </div>
            </div>
          </div>
      <% end %>
    </div>
    """
  end
end
