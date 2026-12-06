defmodule UformWeb.ProgressLive do
  @moduledoc """
  Progress (C4): the steps done so far and every version of the path with
  what changed in it. Reads `Uform.Paths.progress/2` and
  `Uform.Paths.list_versions/1` as of `@today`; PubSub messages only re-read.

  The active version's coach explanation (C5) sits above its diff in
  `#replan-explanation`: the stored one at once, otherwise one call per
  version, with the summary built from the diff standing in when it fails.
  Older versions show only what was stored for them.
  """
  use UformWeb, :live_view

  alias Uform.Coach
  alias Uform.Coach.Result
  alias Uform.Paths
  alias Uform.Paths.{LearningPath, Progress}
  alias Uform.Profiles
  alias UformWeb.{CoachCalls, CoachText, PlanText, PlanUpdates}

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Progress", status: :loading, explanations: %{})
    {:ok, if(connected?(socket), do: socket |> PlanUpdates.subscribe() |> load(), else: socket)}
  end

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  # Asks again for the active version only: the id held in assigns decides,
  # the param just has to agree with it. A call already running changes nothing.
  @impl true
  def handle_event("refresh_explanation", %{"id" => id}, socket) when is_binary(id) do
    case active_version(socket) do
      %LearningPath{id: ^id} = version ->
        if CoachCalls.asking?(socket, :explanations, id),
          do: {:noreply, socket},
          else: {:noreply, start_explanation(socket, version)}

      _other ->
        {:noreply, socket}
    end
  end

  def handle_event("refresh_explanation", _params, socket), do: {:noreply, socket}

  # A version that is gone shows nothing; a crashed task (a coach bug) still
  # shows the summary from the diff.
  @impl true
  def handle_async({:explanations, id}, async_result, socket) do
    %{versions: versions, names: names} = socket.assigns

    on_exit = fn ->
      case Enum.find(versions, &(&1.id == id)) do
        %LearningPath{} = version ->
          sentences = fallback_sentences(version, names)
          {:ok, Coach.explain_replan_fallback(version, sentences, :unavailable)}

        nil ->
          {:error, :not_found}
      end
    end

    {:noreply, CoachCalls.settle(socket, :explanations, id, async_result, on_exit)}
  end

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.progress(scope, today) do
      {:ok, %Progress{} = progress} ->
        socket
        |> assign(
          status: :ready,
          progress: progress,
          names: PlanText.names(Profiles.graph(scope)),
          done_steps: done_steps(progress),
          versions: Paths.list_versions(scope)
        )
        |> ensure_explanation()

      {:error, missing} ->
        assign(socket, status: missing)
    end
  end

  # The active version's explanation: kept if already known (or being asked
  # for, so a reload mid-call changes nothing), else the stored one, else one
  # call. A version without a diff has nothing to explain.
  defp ensure_explanation(socket) do
    case active_version(socket) do
      %LearningPath{} = version -> explain_version(socket, version)
      nil -> socket
    end
  end

  # The active version, when it has a diff to explain.
  defp active_version(socket),
    do: Enum.find(socket.assigns.versions, &(&1.status == :active and is_map(&1.diff)))

  defp explain_version(socket, %LearningPath{id: id} = version) do
    explanations = socket.assigns.explanations

    cond do
      is_map_key(explanations, id) ->
        socket

      cached = Coach.cached_explanation(version) ->
        assign(socket, explanations: Map.put(explanations, id, cached))

      true ->
        start_explanation(socket, version)
    end
  end

  # One call: what is shown stays under it (`{:loading, previous}`).
  defp start_explanation(socket, %LearningPath{id: id} = version) do
    scope = socket.assigns.current_scope
    fallback = fallback_sentences(version, socket.assigns.names)
    figures = PlanText.replan_figures(version.diff)

    CoachCalls.ask(socket, :explanations, id, fn ->
      Coach.explain_replan(scope, id, fallback, figures)
    end)
  end

  defp fallback_sentences(version, names), do: PlanText.replan_sentences(version.diff, names)

  # Whether the active version left done steps behind: its diff marks a
  # removed step done (a goal keeps only its own field's).
  defp left_behind?(versions) do
    case Enum.find(versions, &(&1.status == :active)) do
      %LearningPath{diff: %{"removed" => removed}} when is_list(removed) ->
        Enum.any?(removed, &match?(%{"was" => "done"}, &1))

      _other ->
        false
    end
  end

  # Done steps of the active path, oldest first.
  defp done_steps(%Progress{path: path}) do
    path.steps |> Enum.filter(&(&1.status == :done)) |> Enum.sort_by(& &1.done_at, DateTime)
  end

  ## Text

  defp finish_on(%Progress{} = progress, today) do
    case PlanText.finish_on(progress) do
      nil -> nil
      finish_on -> Format.date(finish_on, today)
    end
  end

  defp version_date(version, today),
    do: Format.date(DateTime.to_date(version.inserted_at), today)

  defp done_date(step, today), do: Format.date(DateTime.to_date(step.done_at), today)

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} chaos={@chaos} active={:progress}>
      <.header>Progress</.header>

      <%= case @status do %>
        <% :loading -> %>
          <.progress_skeleton />
        <% :no_profile -> %>
          <.setup_needed status={:no_profile} />
        <% :no_goal -> %>
          <.setup_needed status={:no_goal}>Pick a goal and uform tracks your progress.</.setup_needed>
        <% :no_path -> %>
          <.setup_needed status={:no_path}>
            Save your goal again and uform plans your sessions.
          </.setup_needed>
        <% :ready -> %>
          <div class="space-y-10">
            <.figures progress={@progress} today={@today} />
            <.columns id="progress-columns">
              <.done_so_far
                steps={@done_steps}
                left_behind?={left_behind?(@versions)}
                today={@today}
              />
              <.versions
                versions={@versions}
                progress={@progress}
                names={@names}
                today={@today}
                explanations={@explanations}
              />
            </.columns>
          </div>
      <% end %>
    </Layouts.app>
    """
  end

  # The three figures, one ruled strip of readings: steps done (with the
  # bar), hours to go and the finish date at the profile's pace.
  attr :progress, Progress, required: true
  attr :today, Date, required: true

  defp figures(assigns) do
    assigns = assign(assigns, :finish_on, finish_on(assigns.progress, assigns.today))

    ~H"""
    <dl
      id="progress-stats"
      class="grid grid-cols-2 border-y border-line sm:grid-cols-[1fr_1fr_1.25fr]"
    >
      <.stat id="stat-done" label="Steps done" class="py-4 pr-4 sm:pr-6">
        <.reading text={"#{@progress.done_count} of #{@progress.step_count}"} />
        <:extra>
          <.progress_bar
            id="stat-done-bar"
            value={@progress.done_count}
            max={@progress.step_count}
            label="Steps done"
            class="max-w-40"
          />
        </:extra>
      </.stat>
      <.stat id="stat-left" label="To go" class="border-l border-line py-4 pl-4 sm:px-6">
        <.reading minutes={@progress.remaining_minutes} />
      </.stat>
      <.stat
        id="stat-finish"
        label="Finish"
        detail={"#{Format.pace(@progress.selected)} pace"}
        class="col-span-2 border-t border-line py-4 sm:col-span-1 sm:border-t-0 sm:border-l sm:pl-6"
      >
        <%= if @finish_on do %>
          <.reading text={@finish_on} />
        <% else %>
          <span class="text-base text-ink-muted">No study time</span>
        <% end %>
      </.stat>
    </dl>
    """
  end

  # The steps marked done, oldest first: a ledger of rows on one surface,
  # each with the level it reached, its study estimate and the day it was
  # done, in a right-hand column of dates. With none, it says nothing is
  # done yet, or nothing on this goal when the old goal's done steps were
  # left behind.
  attr :steps, :list, required: true
  attr :left_behind?, :boolean, default: false
  attr :today, Date, required: true

  defp done_so_far(assigns) do
    ~H"""
    <section id="done-section" aria-labelledby="done-title">
      <h2 id="done-title" class="text-lg text-ink">Done so far</h2>
      <.panel class="mt-3">
        <div :if={@steps == []} id="no-done-steps" class="px-4 py-4 sm:px-5">
          <p class="text-sm text-ink-muted">
            {if @left_behind?, do: "Nothing done on this goal yet.", else: "Nothing done yet."}
          </p>
          <.text_link navigate={~p"/today"} id="open-today" class="mt-1 text-sm">
            Start your first step on Today
          </.text_link>
        </div>
        <ul :if={@steps != []} id="done-steps" class="divide-y divide-line">
          <li
            :for={step <- @steps}
            id={"done-#{step.id}"}
            class="grid grid-cols-[1.75rem_minmax(0,1fr)_auto] items-start gap-x-3 px-4 py-3 sm:gap-x-6 sm:px-5"
          >
            <span class="mt-0.5 flex size-7 items-center justify-center rounded-chip bg-ok-soft text-ok-soft-ink">
              <.icon name="hero-check-mini" class="size-4" />
              <span class="sr-only">Done</span>
            </span>
            <div class="min-w-0">
              <h3 class="text-base text-ink wrap-break-word">{step.name}</h3>
              <p class="mt-0.5 flex flex-wrap items-center gap-x-3 gap-y-0.5 text-sm text-ink-muted">
                <.level_change from={step.from_level} to={step.to_level} />
                <span><.reading minutes={step.est_minutes} class="text-ink" /> of study</span>
              </p>
            </div>
            <p class="pt-0.5 text-sm text-ink">
              <span class="sr-only">Done on</span>
              <.reading text={done_date(step, @today)} />
            </p>
          </li>
        </ul>
      </.panel>
    </section>
    """
  end

  # Every version of the path, newest first, as a trail on one spine: the
  # version in force on a solid cool point, each replan with its diff.
  attr :versions, :list, required: true
  attr :progress, Progress, required: true
  attr :names, :map, required: true
  attr :today, Date, required: true
  attr :explanations, :map, required: true

  defp versions(assigns) do
    ~H"""
    <section id="versions-section" aria-labelledby="versions-title">
      <h2 id="versions-title" class="text-lg text-ink">Versions</h2>
      <p id="versions-intro" class="mt-0.5 text-sm text-ink-muted">
        A new version each time your goal, skills or week change. Done steps carry over when you change goals within the same field.
      </p>
      <.timeline id="versions" class="mt-5">
        <:item
          :for={version <- @versions}
          id={"version-#{version.version}"}
          state={if(version.status == :active, do: :active, else: :superseded)}
        >
          <div class="flex flex-wrap items-baseline gap-x-2 gap-y-1">
            <h3 class="text-base text-ink">
              Version <.reading text={to_string(version.version)} sr={false} />
            </h3>
            <.tag :if={version.status == :active} tone="cool">active</.tag>
            <.reading text={version_date(version, @today)} class="ml-auto text-sm text-ink-muted" />
          </div>
          <.replan_explanation
            :if={version.diff && explanation(version, @explanations)}
            id={
              if(version.status == :active,
                do: "replan-explanation",
                else: "replan-explanation-#{version.version}"
              )
            }
            version_id={version.id}
            version={version.version}
            active?={version.status == :active}
            result={explanation(version, @explanations)}
          />
          <.diff_list
            :if={version.diff}
            diff={version.diff}
            names={@names}
            previous_version={version.version - 1}
            class="mt-2"
          />
          <p :if={!version.diff} class="mt-2 text-sm text-ink-muted">
            <.first_plan version={version} progress={@progress} />
          </p>
        </:item>
      </.timeline>
    </section>
    """
  end

  # What to show for a version's explanation: the live state for the active
  # one, the stored answer for the others (nothing when there is none), so a
  # replan never leaves a stale fallback or spinner on the version it replaced.
  defp explanation(%LearningPath{status: :active} = version, explanations),
    do: Map.get(explanations, version.id) || Coach.cached_explanation(version)

  defp explanation(version, _explanations), do: Coach.cached_explanation(version)

  # The coach's account of a replan: a row with the badge and Ask again, then
  # the text at a reading measure. An AI or saved answer sits on the AI tint;
  # the standard summary (the diff in words) is plain muted text. While the
  # first call runs a skeleton the size of an answer shows; asking again
  # keeps the previous text. Only the active version (`:active?`) can ask
  # again.
  attr :id, :string, required: true
  attr :version_id, :string, required: true
  attr :version, :integer, required: true
  attr :active?, :boolean, required: true
  attr :result, :any, required: true, doc: "a `Result`, `:loading` or `{:loading, Result}`"

  defp replan_explanation(assigns) do
    {shown, busy?} =
      case assigns.result do
        :loading -> {nil, true}
        {:loading, %Result{} = previous} -> {previous, true}
        %Result{} = result -> {result, false}
      end

    assigns =
      assign(assigns,
        shown: shown,
        busy?: busy?,
        standard?: match?(%Result{status: :fallback}, shown),
        retry?: assigns.active? and retry?(shown)
      )

    ~H"""
    <div
      id={@id}
      aria-busy={to_string(@busy?)}
      aria-live={@active? && "polite"}
      class={[
        "mt-2 text-sm",
        !@standard? && "rounded-card bg-ai-soft px-3 py-2.5 text-ai-soft-ink"
      ]}
    >
      <%!-- the badge and "Ask again" only, as tall with or without it, so
           the row never moves. On phones "Ask again" wraps under the badge,
           pulled back by its padding (-ml-4) with the gap grown as much
           (gap-x-7), as the coach notes do. --%>
      <div
        id={"#{@id}-head"}
        class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1 max-sm:min-h-11 max-sm:gap-x-7"
      >
        <%!-- asking again keeps the badge of what is shown, so the row never moves --%>
        <.ai_badge
          id={"#{@id}-badge"}
          status={if(@shown, do: @shown.status, else: :loading)}
          reason={@shown && @shown.reason && CoachText.reason(@shown.reason)}
          label={if(@standard?, do: "Standard summary")}
          asking={@busy? and @shown != nil}
        />
        <.ask_again
          :if={@retry?}
          id={"#{@id}-refresh"}
          event="refresh_explanation"
          phx-value-id={@version_id}
          busy?={@busy?}
          tone={if(@standard?, do: :plain, else: :ai)}
          aria-label={gettext("Ask again: version %{n}", n: @version)}
          class="max-sm:-ml-4"
        />
      </div>
      <%!-- the answer's shape: about three lines, five on a phone --%>
      <div :if={@shown == nil} class="mt-2 max-w-[54ch] space-y-2" aria-hidden="true">
        <div class="skeleton skeleton-on-tint h-4 w-full" />
        <div class="skeleton skeleton-on-tint h-4 w-full" />
        <div class="skeleton skeleton-on-tint h-4 w-3/5" />
        <div class="skeleton skeleton-on-tint h-4 w-full sm:hidden" />
        <div class="skeleton skeleton-on-tint h-4 w-2/5 sm:hidden" />
      </div>
      <p
        :if={@shown}
        id={"#{@id}-text"}
        class={["mt-2 max-w-[54ch] text-pretty", @standard? && "text-ink-muted"]}
      >
        <.sentences list={@shown.value} />
      </p>
    </div>
    """
  end

  # A saved answer that came back with a reason, or the standard summary:
  # the cases where asking again can help.
  defp retry?(%Result{status: :fallback}), do: true
  defp retry?(%Result{status: :cached, reason: reason}), do: reason != nil
  defp retry?(_other), do: false

  # Sentences joined by one space, none after the last.
  attr :list, :list, required: true

  defp sentences(assigns) do
    ~H"""
    <.coach_text text={Enum.map_join(@list, " ", &CoachText.sentence/1)} />
    """
  end

  # Only the active version's steps are loaded, so a superseded first plan is
  # described by its minutes instead of its step count.
  attr :version, :any, required: true
  attr :progress, Progress, required: true

  defp first_plan(%{version: %{status: :active}} = assigns) do
    ~H"""
    First plan: <.reading text={to_string(@progress.step_count)} class="text-ink" /> steps
    """
  end

  defp first_plan(assigns) do
    ~H"""
    First plan: <.reading minutes={@version.total_minutes} class="text-ink" />
    """
  end

  # The loaded layout's shape while the socket connects: the strip of
  # figures, the ledger and the start of the trail.
  defp progress_skeleton(assigns) do
    ~H"""
    <div id="progress-loading" role="status" aria-label="Loading your progress" aria-busy="true">
      <div class="grid grid-cols-2 border-y border-line sm:grid-cols-[1fr_1fr_1.25fr]">
        <div
          :for={n <- 1..3}
          class={[
            "py-4",
            n == 1 && "pr-4",
            n > 1 && "border-l border-line pl-4 sm:pl-6",
            n == 3 && "max-sm:col-span-2 max-sm:border-t max-sm:border-l-0 max-sm:pl-0"
          ]}
        >
          <div class="skeleton h-3.5 w-20" />
          <div class="skeleton mt-2.5 h-6 w-28" />
        </div>
      </div>
      <.columns id="progress-columns-loading" class="mt-10">
        <div>
          <div class="skeleton h-5 w-32" />
          <div class="mt-3 divide-y divide-line rounded-card border border-line bg-surface">
            <.skeleton_rows
              count={3}
              lines={["h-4 w-36", "mt-2 h-3.5 w-44"]}
              aside={:date}
              class="items-start py-3"
            />
          </div>
        </div>
        <div>
          <div class="skeleton h-5 w-24" />
          <div class="skeleton mt-2 h-3.5 w-80 max-w-full" />
          <div class="mt-5 space-y-6 pl-10">
            <div :for={_ <- 1..2}>
              <div class="skeleton h-4 w-28" />
              <div class="skeleton mt-2.5 h-3.5 w-48 max-w-full" />
              <div class="skeleton mt-2.5 h-6 w-64 max-w-full" />
            </div>
          </div>
        </div>
      </.columns>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  # Under the figures, what's done and how the plan changed: stacked, done
  # first, then side by side in two equal columns from lg. The loaded page
  # and its skeleton share it, so the columns don't move when data arrives.
  defp columns(assigns) do
    ~H"""
    <div id={@id} class={["grid gap-10 lg:grid-cols-2 lg:items-start lg:gap-x-12", @class]}>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
