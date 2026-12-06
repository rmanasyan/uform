defmodule UformWeb.GapsLive do
  @moduledoc """
  The gap analysis (C2): what the learner is missing for the active goal
  (current → target level, why, and the time known skills save), what they
  already know, and what they removed.

  The lists come from `Uform.Paths.preview/2`, planned as of `@today` from
  the profile's levels raised by the path's settled steps, so they agree
  with the Path screen: a skill met only through a done step is known, "Done
  in your path". Gaps the planner skips (transfer leaves less than
  `Uform.Planning.Estimator.skip_below_minutes/0`) are listed apart, as
  covered by what the learner knows.

  Removing a skill excludes it from the plan; a prerequisite asks first,
  because uform then treats it as known. Adding one puts a catalog skill or a
  new custom skill into the goal. Every change replans with
  `Uform.Paths.generate/2` in its event handler; PubSub messages only re-read.

  A removed row takes its remove button with it, so focus moves to the next
  row's (the `"focus"` event, which `assets/js/app.js` handles once the page
  is patched), or, after the last row, to the skill's Add back. A skill added
  back, or added from the sheet, takes focus to its row's remove button;
  closing the sheet without adding returns focus to "Add a skill".

  A compact toggle among the header's actions patches `?view=graph` (any
  other value is the list), which draws the same skills as a graph
  (`UformWeb.SkillGraph`, laid out by `UformWeb.GraphLayout`), recomputed
  with every outcome. Its panel takes the column's width; a graph wider
  than that scrolls inside it, and a caption says so. The graph has no
  remove buttons, so a skill added there takes focus back to "Add a skill".
  """
  use UformWeb, :live_view

  alias Uform.Paths
  alias Uform.Planning.Requirement
  alias Uform.Profiles
  alias Uform.Profiles.CustomSkill
  alias Uform.Skills.Graph
  alias UformWeb.{GraphLayout, PlanText, PlanUpdates, SkillGraph, UformComponents}

  @default_level 2

  @impl true
  def mount(_params, _session, socket) do
    socket =
      assign(socket,
        page_title: "Gaps",
        status: :loading,
        confirm: nil,
        adding?: false,
        goal_keys: MapSet.new(),
        view: :list,
        graph_layout: nil
      )

    {:ok, if(connected?(socket), do: socket |> PlanUpdates.subscribe() |> load(), else: socket)}
  end

  # `view` is untrusted: "graph" draws the graph, anything else the list.
  @impl true
  def handle_params(params, _uri, socket) do
    view = if params["view"] == "graph", do: :graph, else: :list
    {:noreply, socket |> assign(view: view) |> assign_graph()}
  end

  ## Events

  @impl true
  def handle_event("ask_remove", %{"key" => key}, socket) when is_binary(key) do
    gap = find_gap(socket.assigns, key)

    case gap && dependents(gap) do
      nil -> {:noreply, put_flash(socket, :error, "That skill isn't in your plan.")}
      [] -> {:noreply, exclude_now(socket, key)}
      dependents -> {:noreply, assign(socket, confirm: %{key: key, dependents: dependents})}
    end
  end

  def handle_event("cancel_remove", _params, socket), do: {:noreply, assign(socket, confirm: nil)}

  def handle_event("set_view", params, socket),
    do: {:noreply, push_patch(socket, to: view_path(params["option"]))}

  def handle_event("exclude", %{"key" => key}, socket) when is_binary(key) do
    case find_gap(socket.assigns, key) do
      nil ->
        {:noreply,
         socket |> assign(confirm: nil) |> put_flash(:error, "That skill isn't in your plan.")}

      _gap ->
        {:noreply, exclude_now(socket, key)}
    end
  end

  def handle_event("include", %{"key" => key}, socket) when is_binary(key) do
    if removed?(socket.assigns, key) do
      case change_plan(socket, &include(&1, key)) do
        {:ok, socket} ->
          {:noreply, push_event(socket, "focus", %{to: after_include(socket, key)})}

        {:error, socket} ->
          {:noreply, socket}
      end
    else
      {:noreply, put_flash(socket, :error, "That skill isn't removed.")}
    end
  end

  # The sheet's own errors belong to its forms: opening it fresh or closing
  # it leaves no error toast behind.
  def handle_event("open_add", _params, %{assigns: %{status: :ready}} = socket),
    do: {:noreply, socket |> assign(adding?: true) |> clear_flash(:error) |> reset_add()}

  def handle_event("open_add", _params, socket), do: {:noreply, socket}

  def handle_event("close_add", _params, socket),
    do: {:noreply, socket |> assign(adding?: false) |> clear_flash(:error)}

  def handle_event("catalog_change", params, socket),
    do: {:noreply, assign_catalog(socket, params)}

  def handle_event("add_catalog", %{"key" => key} = params, socket) when is_binary(key) do
    case parse_level(params["level"] || @default_level) do
      {:ok, level} ->
        socket
        |> change_plan(&add_catalog_skill(&1, key, level))
        |> close_add(socket.assigns.goal_keys)

      :error ->
        {:noreply, put_flash(socket, :error, "Pick a target level from 1 to 4.")}
    end
  end

  def handle_event("add_catalog", _params, socket),
    do: {:noreply, put_flash(socket, :error, "Pick a skill from the list.")}

  def handle_event("custom_change", %{"custom_skill" => params}, socket) when is_map(params) do
    changeset = Profiles.change_custom_skill(socket.assigns.current_scope, custom_attrs(params))
    {:noreply, assign(socket, custom_form: to_form(changeset, action: :validate))}
  end

  def handle_event("custom_change", _params, socket), do: {:noreply, socket}

  def handle_event("add_custom", %{"custom_skill" => params}, socket) when is_map(params) do
    case parse_level(params["level"] || @default_level) do
      {:ok, level} ->
        socket
        |> change_plan(&add_custom_skill(&1, params, level))
        |> close_add(socket.assigns.goal_keys)

      :error ->
        {:noreply, put_flash(socket, :error, "Pick a target level from 1 to 4.")}
    end
  end

  def handle_event("add_custom", _params, socket),
    do: {:noreply, put_flash(socket, :error, "Enter a name for your skill.")}

  # Malformed params (no skill key) change nothing; the flash says so.
  def handle_event(event, _params, socket) when event in ~w(ask_remove exclude include),
    do: {:noreply, put_flash(socket, :error, "That skill isn't in your plan.")}

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns
    graph = Profiles.graph(scope)

    socket =
      assign(socket,
        names: PlanText.names(graph),
        origins: PlanText.origins(graph)
      )

    case Paths.preview(scope, today) do
      {:ok, outcome} -> assign_outcome(socket, Profiles.get_profile(scope), outcome, graph)
      {:error, :no_profile} -> assign(socket, status: :no_profile)
      {:error, :no_goal} -> assign(socket, status: :no_goal)
      {:error, {:cycle, _keys}} -> assign(socket, status: :cycle)
    end
  end

  defp assign_outcome(socket, profile, %{analysis: analysis, plan: plan}, graph) do
    steps = Map.new(plan.steps ++ plan.skipped, &{&1.key, &1})
    skipped = MapSet.new(plan.skipped, & &1.key)

    gaps =
      analysis.gaps
      |> Enum.reject(&(&1.key in skipped))
      |> Enum.sort_by(&(steps[&1.key].position || 0))

    {for_goal, needed_first} = Enum.split_with(gaps, &(:goal in &1.reasons))
    {excluded, included} = Enum.split_with(profile.active_goal.goal_skills, & &1.excluded)
    assumed = Map.new(analysis.assumed, &{&1.key, &1.needed_by})
    confirm = socket.assigns.confirm
    levels = Map.new(profile.skills, &{&1.skill_key, &1.level})
    removed = Enum.map(excluded, &%{key: &1.skill_key, needed_by: assumed[&1.skill_key]})

    socket
    |> assign(
      status: :ready,
      goal_title: profile.active_goal.title,
      for_goal: for_goal,
      needed_first: needed_first,
      steps: steps,
      total_minutes: plan.total_minutes,
      met: analysis.met,
      done_in_path: done_in_path(analysis.met, levels),
      skipped: plan.skipped,
      removed: removed,
      requires: removed_requires(graph, removed),
      goal_keys: MapSet.new(included, & &1.skill_key),
      # another tab may have removed the skill being confirmed
      confirm: if(confirm && Enum.any?(gaps, &(&1.key == confirm.key)), do: confirm)
    )
    |> assign_graph()
  end

  # What each removed skill builds on (its direct prerequisites' keys), so
  # the graph keeps it right of them rather than in the first column.
  defp removed_requires(graph, removed) do
    Map.new(removed, fn %{key: key} ->
      {key, for({prerequisite, _min} <- Graph.requires(graph, key), do: prerequisite)}
    end)
  end

  # The graph is laid out only while it shows, from the outcome's lists.
  defp assign_graph(%{assigns: %{view: :graph, status: :ready} = assigns} = socket) do
    {nodes, edges} = SkillGraph.from_gaps(assigns)
    assign(socket, graph_layout: GraphLayout.layout(nodes, edges))
  end

  defp assign_graph(socket), do: assign(socket, graph_layout: nil)

  defp view_path("graph"), do: ~p"/gaps?view=graph"
  defp view_path(_view), do: ~p"/gaps"

  defp gaps(%{status: :ready} = assigns), do: assigns.for_goal ++ assigns.needed_first
  defp gaps(_assigns), do: []

  # Only keys that are gaps right now can be removed (params are untrusted).
  defp find_gap(assigns, key), do: Enum.find(gaps(assigns), &(&1.key == key))

  # Met skills the profile alone doesn't meet: a done path step raised them
  # (profile level < target <= planned level). Maps each to its profile level.
  defp done_in_path(met, levels) do
    for %Requirement{key: key, target: target} <- met,
        (level = Map.get(levels, key, 0)) < target,
        into: %{},
        do: {key, level}
  end

  defp name(assigns, key), do: PlanText.skill_name(assigns.names, key)

  defp removed?(%{status: :ready, removed: removed}, key),
    do: Enum.any?(removed, &(&1.key == key))

  defp removed?(_assigns, _key), do: false

  defp dependents(%Requirement{reasons: reasons}),
    do: for({:prerequisite_of, key} <- reasons, do: key)

  ## Changing the plan

  # Runs `change` on the assigns (`{:ok, done}` or `{:error, reason}`), then
  # replans and says what happened, with the version before and after.
  defp change_plan(socket, change) do
    before = current_version(socket.assigns.current_scope)

    case change.(socket.assigns) do
      {:ok, done} -> {:ok, replan(socket, before, done)}
      {:error, reason} -> {:error, put_error(socket, reason)}
    end
  end

  defp exclude_now(socket, key) do
    order = Enum.map(gaps(socket.assigns), & &1.key)

    case socket |> assign(confirm: nil) |> change_plan(&exclude(&1, key)) do
      {:ok, socket} -> push_event(socket, "focus", %{to: after_exclude(socket, order, key)})
      {:error, socket} -> socket
    end
  end

  # Where focus goes once `key`'s row is gone: the remove button of the row
  # that followed it (or, after the last row, the one before), else the
  # skill's Add back under Removed.
  defp after_exclude(socket, order, key) do
    {before, rest} = Enum.split_while(order, &(&1 != key))
    left = MapSet.new(gaps(socket.assigns), & &1.key)

    case Enum.find(Enum.drop(rest, 1) ++ Enum.reverse(before), &(&1 in left)) do
      nil -> if removed?(socket.assigns, key), do: "#include-#{key}", else: "#add-skill"
      next -> "#remove-#{next}"
    end
  end

  # Once `key` is back in the plan: its row's remove button, or, when what you
  # know already covers it, the next Add back.
  defp after_include(%{assigns: assigns}, key) do
    if find_gap(assigns, key), do: "#remove-#{key}", else: next_add_back(assigns)
  end

  defp next_add_back(%{status: :ready, removed: [next | _]}), do: "#include-#{next.key}"
  defp next_add_back(_assigns), do: "#add-skill"

  defp exclude(%{current_scope: scope} = assigns, key) do
    with {:ok, _goal_skill} <- Profiles.exclude_goal_skill(scope, key),
         do: {:ok, "Removed #{name(assigns, key)}"}
  end

  defp include(%{current_scope: scope} = assigns, key) do
    with :ok <- Profiles.include_goal_skill(scope, key),
         do: {:ok, "Added back #{name(assigns, key)}"}
  end

  defp add_catalog_skill(%{current_scope: scope} = assigns, key, level) do
    with {:ok, _goal_skill} <- Profiles.add_goal_skill(scope, key, level),
         do: {:ok, "Added #{name(assigns, key)}"}
  end

  defp add_custom_skill(%{current_scope: scope}, params, level) do
    with {:ok, %{custom_skill: skill}} <-
           Profiles.add_custom_goal_skill(scope, custom_attrs(params), level),
         do: {:ok, "Added #{skill.name}"}
  end

  defp replan(socket, before, done) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.generate(scope, today) do
      {:ok, path} ->
        # a stale error (a failed add before this one) no longer applies
        socket
        |> load()
        |> clear_flash(:error)
        |> put_flash(:info, PlanText.replanned(done, before, path.version))

      {:error, _reason} ->
        socket
        |> load()
        |> put_flash(:error, "#{done}, but the path couldn't be updated. Try again.")
    end
  end

  defp current_version(scope) do
    case Paths.list_versions(scope) do
      [latest | _] -> latest.version
      [] -> nil
    end
  end

  defp put_error(socket, %Ecto.Changeset{data: %CustomSkill{}} = changeset) do
    socket
    |> assign(custom_form: to_form(changeset))
    |> put_flash(:error, "Couldn't add your skill. Fix the fields marked below.")
    |> push_event("focus", %{to: "#custom-name"})
  end

  defp put_error(socket, :unknown_skill),
    do: put_flash(socket, :error, "That skill isn't in the catalog.")

  defp put_error(socket, :no_goal), do: put_flash(socket, :error, "Pick a goal first.")

  defp put_error(socket, _reason),
    do: put_flash(socket, :error, "Couldn't change your goal. Try again.")

  # The sheet closes once the skill is added, and focus goes to the new
  # row's remove button (or back to "Add a skill" when what you know already
  # covers it, or in the graph, which has no rows); on an error the sheet
  # stays open.
  defp close_add({:ok, socket}, goal_keys_before) do
    added =
      socket.assigns.goal_keys
      |> MapSet.difference(goal_keys_before)
      |> Enum.find(&find_gap(socket.assigns, &1))

    to = if added && socket.assigns.view == :list, do: "#remove-#{added}", else: "#add-skill"
    {:noreply, socket |> assign(adding?: false) |> push_event("focus", %{to: to})}
  end

  defp close_add({:error, socket}, _goal_keys_before), do: {:noreply, socket}

  ## Adding a skill (params are untrusted)

  defp reset_add(socket) do
    changeset = Profiles.change_custom_skill(socket.assigns.current_scope)
    socket |> assign_catalog(%{}) |> assign(custom_form: to_form(changeset))
  end

  defp assign_catalog(socket, params) do
    query = if is_binary(params["q"]), do: params["q"], else: ""
    results = PlanText.search_skills(socket.assigns.names, query, [])
    key = params["key"]

    key =
      if Enum.any?(results, &(elem(&1, 0) == key)) and key not in socket.assigns.goal_keys,
        do: key

    level =
      case parse_level(params["level"]) do
        {:ok, level} -> level
        :error -> @default_level
      end

    assign(socket,
      catalog_form: to_form(%{"q" => query, "key" => key, "level" => level}),
      catalog_results: results
    )
  end

  # The form's name, target level and "builds on" key, plus the one
  # prerequisite edge that key becomes.
  defp custom_attrs(params) do
    prerequisites =
      case params["builds_on"] do
        key when is_binary(key) and key != "" -> [%{"key" => key, "min_level" => 2}]
        _ -> []
      end

    params
    |> Map.take(["name", "builds_on", "level"])
    |> Map.put("prerequisites", prerequisites)
  end

  defp parse_level(level) when level in 1..4, do: {:ok, level}

  defp parse_level(level) when is_binary(level) do
    case Integer.parse(level) do
      {n, ""} when n in 1..4 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_level(_level), do: :error

  ## Text

  defp builds_on_line(names, [_one] = keys),
    do: PlanText.join(names_of(names, keys)) <> " builds on it"

  defp builds_on_line(names, keys), do: PlanText.join(names_of(names, keys)) <> " build on it"

  defp names_of(names, keys), do: Enum.map(keys, &PlanText.skill_name(names, &1))

  defp met_line(%Requirement{current: current, target: target}),
    do: "You're at #{Format.level_name(current)}, the goal needs #{Format.level_name(target)}."

  defp removed_line(%{needed_by: [_ | _] = needed_by}, names),
    do: "Treated as known. Needed for #{PlanText.join(names_of(names, needed_by))}."

  defp removed_line(_item, _names), do: "Not in your plan."

  defp skill_options(names) do
    names
    |> Enum.sort_by(fn {key, name} -> {String.downcase(name), key} end)
    |> Enum.map(fn {key, name} -> {name, key} end)
  end

  # A prerequisite asks first, in a sheet the server opens. show_sheet/2
  # remembers what has focus, and closing returns it there; JS.focus/0 makes
  # sure that is this button even where a click doesn't focus one (Safari).
  defp remove_click(%Requirement{key: key} = gap) do
    case dependents(gap) do
      [] -> JS.push("exclude", value: %{key: key})
      _dependents -> JS.focus() |> JS.push("ask_remove", value: %{key: key})
    end
  end

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={:gaps}>
      <.header>
        Your gaps
        <:subtitle :if={@status == :ready}>
          Your goal is <span class="text-ink">{@goal_title}</span>.
          Add or remove a skill and your path updates.
        </:subtitle>
        <:subtitle :if={@status == :loading}>
          <span class="skeleton inline-block h-4 w-80 max-w-full align-middle" aria-hidden="true" />
        </:subtitle>
        <:actions :if={@status in [:loading, :ready]}>
          <.segmented
            id="gaps-view"
            label="Show your skills as"
            event="set_view"
            selected={@view}
            size={:sm}
          >
            <:option value={:list}>List</:option>
            <:option value={:graph}>Graph</:option>
          </.segmented>
        </:actions>
      </.header>

      <%= case @status do %>
        <% :loading -> %>
          <.gaps_skeleton :if={@view == :list} />
          <.graph_skeleton :if={@view == :graph} />
        <% :no_profile -> %>
          <.setup_needed status={:no_profile} />
        <% :no_goal -> %>
          <.setup_needed status={:no_goal}>
            Pick a goal and uform works out the skills it takes.
          </.setup_needed>
        <% :cycle -> %>
          <.empty_state id="plan-error" icon="hero-exclamation-triangle" title="Can't plan this goal">
            Some of its skills build on each other in a loop. Pick another goal to continue.
            <:actions>
              <.button navigate={~p"/profile?step=goal"} id="change-goal" variant="primary">
                Change your goal
              </.button>
            </:actions>
          </.empty_state>
        <% :ready when @view == :graph -> %>
          <.graph_view layout={@graph_layout} />
        <% :ready -> %>
          <%!-- what to learn leads; from lg what's left out sits beside it --%>
          <Layouts.split id="gaps-split">
            <:main>
              <.to_learn
                for_goal={@for_goal}
                needed_first={@needed_first}
                steps={@steps}
                total_minutes={@total_minutes}
                names={@names}
                origins={@origins}
              />
            </:main>
            <:aside>
              <.left_out
                met={@met}
                done_in_path={@done_in_path}
                skipped={@skipped}
                removed={@removed}
                names={@names}
                origins={@origins}
              />
            </:aside>
          </Layouts.split>
      <% end %>

      <.confirm_remove :if={@confirm} confirm={@confirm} names={@names} />
      <.add_skill_sheet
        :if={@adding?}
        catalog_form={@catalog_form}
        catalog_results={@catalog_results}
        custom_form={@custom_form}
        goal_keys={@goal_keys}
        names={@names}
      />
    </Layouts.app>
    """
  end

  # What stands between you and the goal, as one ledger: the goal's own
  # skills, then the ones they build on, each row's hours in the right-hand
  # column. "Add a skill" heads it, since a new skill lands in it.
  attr :for_goal, :list, required: true
  attr :needed_first, :list, required: true
  attr :steps, :map, required: true
  attr :total_minutes, :integer, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true

  defp to_learn(assigns) do
    gaps = assigns.for_goal ++ assigns.needed_first

    steps = Enum.map(gaps, &assigns.steps[&1.key])

    assigns =
      assign(assigns,
        count: length(gaps),
        # years of experience scale every estimate alike, so the list says it once
        experience: PlanText.experience_factor(steps),
        # the bars share one scale, the longest gap, so they read as relative size
        scale:
          UformComponents.bar_scale(
            for %{} = s <- steps, do: {s.minutes, s.base_minutes, s.discount}
          )
      )

    ~H"""
    <section id="to-learn" aria-labelledby="to-learn-title">
      <div class="flex items-center justify-between gap-4">
        <h2 id="to-learn-title" class="text-lg text-ink">To learn</h2>
        <.add_skill_button />
      </div>
      <p :if={@count > 0} id="to-learn-total" class="mt-1 text-sm text-ink-muted text-pretty">
        <.reading text={to_string(@count)} class="text-ink" /> {Format.noun(@count, "skill")},
        <.reading minutes={@total_minutes} class="text-ink" /> of study in all.
        <span :if={@experience}>
          Estimates include <.experience_note factor={@experience} />.
        </span>
      </p>

      <.panel class="mt-3">
        <p :if={@count == 0} id="nothing-to-learn" class="px-4 py-4 text-sm text-ink-muted sm:px-5">
          Nothing to learn. You already have every skill this goal needs.
        </p>
        <.gap_group
          :if={@for_goal != []}
          id="for-goal"
          title="For your goal"
          gaps={@for_goal}
          steps={@steps}
          scale={@scale}
          names={@names}
          origins={@origins}
        />
        <.gap_group
          :if={@needed_first != []}
          id="needed-first"
          title="Needed first"
          hint="The skills above build on these."
          gaps={@needed_first}
          steps={@steps}
          scale={@scale}
          names={@names}
          origins={@origins}
          class={@for_goal != [] && "border-t border-line"}
        />
      </.panel>
    </section>
    """
  end

  # The screen's one primary action, heading the list's ledger and the
  # graph alike, since a new skill lands in both.
  defp add_skill_button(assigns) do
    ~H"""
    <.button
      id="add-skill"
      variant="primary"
      phx-click={JS.focus() |> JS.push("open_add")}
      class="shrink-0"
    >
      <.icon name="hero-plus-mini" class="size-4" /> Add a skill
    </.button>
    """
  end

  # The same skills as a graph, each to the right of what it builds on. The
  # graph keeps its size, and its panel takes the column's width. Where it
  # can't fit it scrolls sideways in the panel, and the caption says so: two
  # or more columns below sm; four or more below 59.125rem (946 px), where
  # four columns (856 px), the panel's padding and border (42 px) and the
  # page's padding (48 px) first fit; five or more above that, since the
  # column stops at 61rem.
  attr :layout, GraphLayout, required: true

  defp graph_view(assigns) do
    assigns = assign(assigns, :columns, GraphLayout.columns(assigns.layout))

    ~H"""
    <section id="graph-view" aria-labelledby="graph-view-title">
      <div class="flex items-center justify-between gap-4">
        <h2 id="graph-view-title" class="text-lg text-ink">How your skills connect</h2>
        <.add_skill_button />
      </div>
      <p class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
        Each skill sits to the right of the skills it builds on, and your goal's own
        skills have an amber edge. To remove one, use the list.
      </p>
      <p
        :if={@columns > 1}
        id="graph-scroll-hint"
        class={[
          "mt-2 hidden items-center gap-1.5 text-sm text-ink-muted",
          "max-sm:flex",
          @columns > 3 && "sm:max-[59.125rem]:flex",
          @columns > 4 && "min-[59.125rem]:flex"
        ]}
      >
        <.icon name="hero-arrows-right-left-mini" class="size-4 shrink-0 text-ink-faint" />
        Scroll sideways to see all {@columns} columns.
      </p>
      <.panel class="mt-3">
        <.skill_graph
          id="skill-graph"
          layout={@layout}
          label="Your goal's skills as a graph"
          class="rounded-card p-4 sm:p-5"
        />
      </.panel>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :hint, :string, default: nil
  attr :gaps, :list, required: true
  attr :steps, :map, required: true
  attr :scale, :integer, default: nil, doc: "the bars' shared scale"
  attr :names, :map, required: true
  attr :origins, :map, required: true
  attr :class, :any, default: nil

  defp gap_group(assigns) do
    ~H"""
    <div id={@id} class={@class}>
      <.group_head title={@title} hint={@hint} />
      <ul class="divide-y divide-line">
        <.gap_row
          :for={gap <- @gaps}
          gap={gap}
          step={@steps[gap.key]}
          scale={@scale}
          names={@names}
          origin={@origins[gap.key]}
        />
      </ul>
    </div>
    """
  end

  # A gap as a row of the ledger: the skill and its level change; on the
  # right its hours (the reading beside the struck baseline, and a small
  # bar whose hatch is the time transfer saves) and the remove button; under
  # the name the transfer that explains the hours and why the goal needs it.
  attr :gap, Requirement, required: true
  attr :step, :any, default: nil, doc: "the plan step for this skill, if any"
  attr :scale, :integer, default: nil, doc: "the bars' shared scale"
  attr :names, :map, required: true
  attr :origin, :atom, default: :kit

  defp gap_row(assigns) do
    %{gap: gap, step: step, names: names} = assigns

    assigns =
      assign(assigns,
        name: PlanText.skill_name(names, gap.key),
        from: step && step.transfer_from && PlanText.skill_name(names, step.transfer_from),
        note: step && step.discount > 0 && step.transfer_note
      )

    ~H"""
    <li
      id={"gap-#{@gap.key}"}
      class="grid grid-cols-[minmax(0,1fr)_auto] gap-x-3 px-4 py-3.5 sm:grid-cols-[minmax(0,1fr)_var(--hours-col)_auto] sm:gap-x-6 sm:px-5"
    >
      <div class="col-start-1 row-start-1 flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1">
        <h4 class="text-lg text-ink">{@name}</h4>
        <.origin_tag origin={@origin} />
        <.tag :if={@gap.importance == :recommended}>Optional</.tag>
        <.level_change
          from={@gap.current}
          to={@gap.target}
          class="basis-full sm:ml-1 sm:basis-auto"
        />
      </div>

      <div class="col-start-2 row-start-1 pt-1 sm:col-start-3">
        <.remove_button
          id={"remove-#{@gap.key}"}
          label={"Remove #{@name}"}
          phx-click={remove_click(@gap)}
        />
      </div>

      <%!-- the hours: under the name on phones; from sm a column of one
           width down the list, its reading, struck baseline and bar (from
           zero) all starting on its left edge --%>
      <div
        :if={@step}
        class="col-start-1 col-end-3 row-start-2 mt-2 min-w-0 sm:col-start-2 sm:col-end-3 sm:row-start-1 sm:row-end-3 sm:mt-0.5"
      >
        <p class="flex flex-wrap items-baseline gap-x-2">
          <.reading minutes={@step.minutes} class="text-base text-ink" />
          <.struck :if={@step.base_minutes > @step.minutes} minutes={@step.base_minutes} />
        </p>
        <.estimate_bar
          minutes={@step.minutes}
          base_minutes={@step.base_minutes}
          discount={@step.discount}
          scale_minutes={@scale}
          show_label={false}
          class="mt-2 w-full"
        />
      </div>

      <div class="col-start-1 col-end-3 row-start-3 min-w-0 sm:col-end-2 sm:row-start-2">
        <p :if={@step && @step.discount > 0} class="mt-2 text-sm">
          <.transfer_phrase discount={@step.discount} from={@from} />
        </p>
        <p :if={@note} class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">{@note}</p>
        <ul class="mt-2 max-w-prose space-y-0.5 text-sm text-ink-muted">
          <li
            :for={reason <- PlanText.reasons(@gap.reasons, @names, @gap.importance)}
            class="flex items-start gap-1.5"
          >
            <.icon name="hero-link-mini" class="mt-0.5 size-3.5 shrink-0 text-ink-faint" />
            <span>{reason}</span>
          </li>
        </ul>
      </div>
    </li>
    """
  end

  attr :id, :string, default: nil
  attr :title, :string, required: true
  attr :hint, :string, default: nil

  # A group's head inside a surface: its name, and what it holds.
  defp group_head(assigns) do
    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-2 px-4 pt-3.5 sm:px-5">
      <h3 id={@id} class="text-sm text-ink">{@title}</h3>
      <p :if={@hint} class="text-sm text-ink-muted">{@hint}</p>
    </div>
    """
  end

  # What the plan leaves out, as one quieter surface: what you already know,
  # what that covers, and what you removed, each a group of rows.
  attr :met, :list, required: true
  attr :done_in_path, :map, required: true, doc: "met keys a done step raised, to profile levels"
  attr :skipped, :list, required: true, doc: "the steps the planner skipped"
  attr :removed, :list, required: true
  attr :names, :map, required: true
  attr :origins, :map, required: true

  defp left_out(assigns) do
    ~H"""
    <section id="left-out" aria-labelledby="left-out-title">
      <h2 id="left-out-title" class="text-lg text-ink">Left out of your path</h2>
      <.panel tone="sunk" class="mt-3 divide-y divide-line">
        <section :if={@met != [] or @skipped == []} id="known" aria-labelledby="known-title">
          <.group_head id="known-title" title="You already know" />
          <ul :if={@met != []} class="divide-y divide-line">
            <li :for={req <- @met} id={"known-#{req.key}"} class="px-4 py-3 sm:px-5">
              <.known_name name={PlanText.skill_name(@names, req.key)} origin={@origins[req.key]} />
              <%= case Map.fetch(@done_in_path, req.key) do %>
                <% {:ok, level} -> %>
                  <p class="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm">
                    <.level_change from={level} to={req.target} />
                    <span class="inline-flex items-center gap-1 text-ok">
                      <.icon name="hero-check-mini" class="size-4" /> Done in your path.
                    </span>
                  </p>
                <% :error -> %>
                  <p class="mt-0.5 text-sm text-ink-muted">{met_line(req)}</p>
              <% end %>
            </li>
          </ul>
          <p :if={@met == []} class="px-4 pt-1 pb-3.5 text-sm text-ink-muted sm:px-5">
            None of this goal's skills are covered by what you know yet.
          </p>
        </section>

        <section :if={@skipped != []} id="covered" aria-labelledby="covered-title">
          <.group_head id="covered-title" title="Covered by what you know" />
          <ul class="divide-y divide-line">
            <li :for={step <- @skipped} id={"known-#{step.key}"} class="px-4 py-3 sm:px-5">
              <.known_name name={PlanText.skill_name(@names, step.key)} origin={@origins[step.key]} />
              <.level_change from={step.from} to={step.to} class="mt-1" />
              <p class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
                <.why_skipped reason={PlanText.skipped_reason_parts(step, @names)} />
              </p>
              <p :if={step.transfer_note} class="mt-1 max-w-prose text-sm text-ink-muted text-pretty">
                {step.transfer_note}
              </p>
            </li>
          </ul>
        </section>

        <section :if={@removed != []} id="removed" aria-labelledby="removed-title">
          <.group_head id="removed-title" title="Removed" hint="Add one back any time." />
          <ul class="divide-y divide-line">
            <li
              :for={item <- @removed}
              id={"removed-#{item.key}"}
              class="flex items-center justify-between gap-3 px-4 py-3 sm:px-5"
            >
              <div class="min-w-0">
                <p class="flex flex-wrap items-center gap-x-2 gap-y-1">
                  <span class="min-w-0 font-medium text-ink-muted line-through decoration-ink-faint wrap-break-word">
                    {PlanText.skill_name(@names, item.key)}
                  </span>
                  <.origin_tag origin={@origins[item.key]} />
                </p>
                <p class="mt-0.5 text-sm text-ink-muted">{removed_line(item, @names)}</p>
              </div>
              <.button
                id={"include-#{item.key}"}
                size="sm"
                aria-label={"Add back #{PlanText.skill_name(@names, item.key)}"}
                phx-click={JS.push("include", value: %{key: item.key})}
                class="shrink-0"
              >
                Add back
              </.button>
            </li>
          </ul>
        </section>
      </.panel>
    </section>
    """
  end

  attr :name, :string, required: true
  attr :origin, :atom, default: :kit

  defp known_name(assigns) do
    ~H"""
    <p class="flex flex-wrap items-center gap-x-2 gap-y-1">
      <span class="min-w-0 font-medium text-ink wrap-break-word">{@name}</span>
      <.origin_tag origin={@origin} />
    </p>
    """
  end

  attr :confirm, :map, required: true
  attr :names, :map, required: true

  defp confirm_remove(assigns) do
    assigns = assign(assigns, :name, PlanText.skill_name(assigns.names, assigns.confirm.key))

    ~H"""
    <.sheet id="confirm-remove" show on_cancel={JS.push("cancel_remove")}>
      <:title>Remove {@name}?</:title>
      <p class="text-ink-muted text-pretty">
        {builds_on_line(@names, @confirm.dependents)}, so uform will treat {@name} as already known.
      </p>
      <%!-- "Keep it" comes first, so the sheet focuses it. A long name
           truncates in the button; the title above holds it whole. --%>
      <:actions>
        <.button id="cancel-remove" phx-click={JS.exec("data-cancel", to: "#confirm-remove")}>
          Keep it
        </.button>
        <.button
          id="confirm-remove-button"
          variant="danger"
          phx-click={JS.push("exclude", value: %{key: @confirm.key})}
          class="max-w-full"
        >
          <span class="min-w-0 truncate">Remove {@name}</span>
        </.button>
      </:actions>
    </.sheet>
    """
  end

  attr :catalog_form, Phoenix.HTML.Form, required: true
  attr :catalog_results, :list, required: true
  attr :custom_form, Phoenix.HTML.Form, required: true
  attr :goal_keys, :any, required: true
  attr :names, :map, required: true

  defp add_skill_sheet(assigns) do
    assigns = assign(assigns, :query, String.trim(assigns.catalog_form[:q].value))

    ~H"""
    <.sheet id="add-skill-sheet" show on_cancel={JS.push("close_add")}>
      <:title>Add a skill</:title>

      <.form
        for={@catalog_form}
        id="catalog-form"
        phx-change="catalog_change"
        phx-submit="add_catalog"
      >
        <h3 class="mb-3 text-base text-ink">From the catalog</h3>
        <.input
          field={@catalog_form[:q]}
          id="catalog-search"
          type="search"
          label="Find a skill"
          placeholder="GraphQL, Rust, Kafka"
          autocomplete="off"
          phx-debounce="200"
        />
        <fieldset :if={@catalog_results != []} id="catalog-results" class="mb-4">
          <legend class="sr-only">Pick a skill</legend>
          <div class="flex flex-wrap gap-1.5">
            <label
              :for={{key, name} <- @catalog_results}
              for={"catalog-#{key}"}
              class={[
                "group inline-flex min-h-8 max-w-full cursor-pointer items-center gap-1.5 rounded-control border px-2.5 py-1 text-sm font-medium max-sm:min-h-11",
                "border-line-strong bg-surface text-ink",
                "transition-[background-color,border-color,color,box-shadow,translate] duration-(--motion-fast) ease-out-soft",
                "hover:bg-sunk active:translate-y-px",
                "has-checked:border-primary has-checked:bg-sun-soft has-checked:text-sun-soft-ink has-checked:shadow-selected",
                "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary",
                "has-disabled:cursor-not-allowed has-disabled:opacity-55 has-disabled:hover:bg-surface has-disabled:active:translate-none"
              ]}
            >
              <input
                type="radio"
                id={"catalog-#{key}"}
                name="key"
                value={key}
                checked={@catalog_form[:key].value == key}
                disabled={key in @goal_keys}
                class="sr-only"
              />
              <.icon name="hero-check-mini" class="hidden size-4 shrink-0 group-has-checked:block" />
              <span class="min-w-0 wrap-break-word">{name}</span>
              <.tag :if={key in @goal_keys}>Already in your goal</.tag>
            </label>
          </div>
        </fieldset>
        <p
          :if={@catalog_results == [] && @query != ""}
          id="no-catalog-match"
          role="status"
          class="mb-4 text-sm text-ink-muted wrap-break-word"
        >
          No skill matches “{@query}”. Add it as your own skill below.
        </p>
        <.field label="Target level" class="mb-4">
          <.level_picker
            id="catalog-level"
            name="level"
            value={@catalog_form[:level].value}
            label="Target level for the catalog skill"
            min={1}
            size="sm"
          />
        </.field>
        <.button
          type="submit"
          id="add-catalog-button"
          variant="primary"
          disabled={is_nil(@catalog_form[:key].value)}
          class="w-full sm:w-auto"
        >
          Add to goal
        </.button>
      </.form>

      <.form
        for={@custom_form}
        id="custom-skill-form"
        phx-change="custom_change"
        phx-submit="add_custom"
        class="mt-6 border-t border-line pt-5"
      >
        <h3 class="mb-3 text-base text-ink">Your own skill</h3>
        <.input
          field={@custom_form[:name]}
          id="custom-name"
          label="Name"
          placeholder="Ash Framework"
          autocomplete="off"
        />
        <.input
          field={@custom_form[:builds_on]}
          id="custom-builds-on"
          type="select"
          label="Builds on"
          hint="Optional. uform plans it first, up to working level."
          prompt="Nothing in particular"
          options={skill_options(@names)}
        />
        <.field label="Target level" class="mb-4">
          <.level_picker
            id="custom-level"
            name={@custom_form[:level].name}
            value={@custom_form[:level].value || 2}
            label="Target level for your skill"
            min={1}
            size="sm"
          />
        </.field>
        <.button type="submit" id="add-custom-button" class="w-full sm:w-auto">
          Create and add
        </.button>
      </.form>
    </.sheet>
    """
  end

  # The ledger's shape while the socket connects: the head with its action,
  # then four rows with their hours column; beside it from lg, "Left out of
  # your path".
  defp gaps_skeleton(assigns) do
    ~H"""
    <div id="gaps-loading" role="status" aria-label="Loading your gaps" aria-busy="true">
      <Layouts.split id="gaps-loading-split">
        <:main>
          <div>
            <div class="flex items-center justify-between gap-4">
              <div class="skeleton h-5 w-24" />
              <div class="skeleton h-10 w-32 shrink-0 max-sm:h-11" />
            </div>
            <div class="skeleton mt-1.5 h-3.5 w-72 max-w-full" />
            <div class="mt-3 rounded-card border border-line bg-surface">
              <div class="px-4 pt-3.5 sm:px-5"><div class="skeleton h-3.5 w-24" /></div>
              <div class="divide-y divide-line">
                <.skeleton_rows
                  marker={false}
                  lines={["h-5 w-56", "mt-3 h-3.5 w-40", "mt-2 h-3.5 w-32"]}
                  hours_from_sm
                  remove
                />
              </div>
            </div>
          </div>
        </:main>
        <:aside>
          <%!-- "Left out of your path": its head, then its sunk panel's rows --%>
          <div>
            <div class="flex h-7 items-center"><div class="skeleton h-5 w-44" /></div>
            <div class="mt-3 divide-y divide-line rounded-card bg-sunk">
              <div :for={_ <- 1..3} class="px-4 py-3 sm:px-5">
                <div class="skeleton h-4 w-28" />
                <div class="skeleton mt-2 h-3.5 w-48 max-w-full" />
              </div>
            </div>
          </div>
        </:aside>
      </Layouts.split>
    </div>
    """
  end

  # The graph view's shape while the socket connects: the head with its
  # action, the lede, then the panel the graph fills.
  defp graph_skeleton(assigns) do
    ~H"""
    <div id="gaps-loading" role="status" aria-label="Loading your gaps" aria-busy="true">
      <div class="flex items-center justify-between gap-4">
        <div class="skeleton h-5 w-48" />
        <div class="skeleton h-10 w-32 shrink-0 max-sm:h-11" />
      </div>
      <div class="skeleton mt-1.5 h-3.5 w-96 max-w-full" />
      <div class="mt-3 rounded-card border border-line bg-surface p-4 sm:p-5">
        <div class="skeleton h-64 w-full" />
      </div>
    </div>
    """
  end
end
