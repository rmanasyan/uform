defmodule UformWeb.ProgressLive do
  @moduledoc """
  Progress (C4): the steps done so far and every version of the path with
  what changed in it. Reads `Uform.Paths.progress/2` and
  `Uform.Paths.list_versions/1` as of `@today`; PubSub messages only re-read.
  """
  use UformWeb, :live_view

  alias Uform.Paths
  alias Uform.Paths.Progress
  alias Uform.Profiles
  alias UformWeb.PlanText

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Progress", status: :loading)
    {:ok, if(connected?(socket), do: subscribe_and_load(socket), else: socket)}
  end

  defp subscribe_and_load(socket) do
    scope = socket.assigns.current_scope
    :ok = Profiles.subscribe(scope)
    :ok = Paths.subscribe(scope)
    load(socket)
  end

  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:profile_changed, _user_id}, socket), do: {:noreply, load(socket)}
  def handle_info({:path_changed, _path_id}, socket), do: {:noreply, load(socket)}

  ## Loading

  defp load(socket) do
    %{current_scope: scope, today: today} = socket.assigns

    case Paths.progress(scope, today) do
      {:ok, %Progress{} = progress} ->
        assign(socket,
          status: :ready,
          progress: progress,
          names: PlanText.names(Profiles.graph(scope)),
          done_steps: done_steps(progress),
          versions: Paths.list_versions(scope)
        )

      {:error, :no_profile} ->
        assign(socket, status: :no_profile)

      {:error, :no_path} ->
        assign(socket, status: no_path_status(Profiles.get_profile(scope)))
    end
  end

  defp no_path_status(%{active_goal: nil}), do: :no_goal
  defp no_path_status(_profile), do: :no_path

  # Done steps of the active path, oldest first.
  defp done_steps(%Progress{path: path}) do
    path.steps |> Enum.filter(&(&1.status == :done)) |> Enum.sort_by(& &1.done_at, DateTime)
  end

  ## Text

  defp finish_text(%Progress{} = progress, today) do
    case PlanText.finish_on(progress) do
      nil -> "No study time"
      finish_on -> Format.date(finish_on, today)
    end
  end

  # Only the active version's steps are loaded, so a superseded first plan is
  # described by its minutes instead of its step count.
  defp first_plan(%{status: :active}, %Progress{step_count: count}),
    do: "First plan: #{count} steps"

  defp first_plan(version, _progress), do: "First plan: #{Format.duration(version.total_minutes)}"

  defp version_date(version, today),
    do: Format.date(DateTime.to_date(version.inserted_at), today)

  defp done_date(step, today), do: Format.date(DateTime.to_date(step.done_at), today)

  ## Rendering

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:progress}>
      <.header>Progress</.header>

      <%= case @status do %>
        <% :loading -> %>
          <.panel id="progress-loading" class="p-5 sm:p-6">
            <.skeleton lines={5} label="Loading your progress" />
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
            Pick a goal and uform tracks your progress.
            <:actions>
              <.button navigate={~p"/profile?step=goal"} id="pick-goal" variant="primary">
                Pick a goal
              </.button>
            </:actions>
          </.empty_state>
        <% :no_path -> %>
          <.empty_state id="no-path" icon="hero-map" title="No path yet">
            Save your goal again and uform plans your sessions.
            <:actions>
              <.button navigate={~p"/profile?step=goal"} id="plan-goal" variant="primary">
                Review your goal
              </.button>
            </:actions>
          </.empty_state>
        <% :ready -> %>
          <div class="space-y-10">
            <div id="progress-stats" class="grid grid-cols-3 gap-4">
              <.stat id="stat-done" label="steps done">
                {@progress.done_count} of {@progress.step_count}
              </.stat>
              <.stat id="stat-left" label="to go">
                {Format.duration(@progress.remaining_minutes)}
              </.stat>
              <.stat
                id="stat-finish"
                label="finish"
                detail={"#{Format.pace(@progress.selected)} pace"}
              >
                {finish_text(@progress, @today)}
              </.stat>
            </div>

            <section id="done-section" aria-labelledby="done-title">
              <h2
                id="done-title"
                class="font-display text-xl font-semibold tracking-tight text-ink"
              >
                Done so far
              </h2>
              <p :if={@done_steps == []} id="no-done-steps" class="mt-2 text-sm text-ink-muted">
                Nothing done yet. Your first step is on Today.
              </p>
              <ul :if={@done_steps != []} id="done-steps" class="mt-3 space-y-2">
                <li
                  :for={step <- @done_steps}
                  id={"done-#{step.id}"}
                  class="flex flex-wrap items-baseline justify-between gap-x-4"
                >
                  <span class="font-medium text-ink">{step.name}</span>
                  <span class="text-sm text-ink-muted tabular-nums">
                    {done_date(step, @today)}
                  </span>
                </li>
              </ul>
            </section>

            <section id="versions-section" aria-labelledby="versions-title">
              <h2
                id="versions-title"
                class="font-display text-xl font-semibold tracking-tight text-ink"
              >
                Versions
              </h2>
              <.timeline id="versions" class="mt-4">
                <:item
                  :for={version <- @versions}
                  id={"version-#{version.version}"}
                  state={if(version.status == :active, do: :done, else: :pending)}
                >
                  <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
                    <p class="font-medium text-ink">Version {version.version}</p>
                    <.tag :if={version.status == :active} tone="primary">active</.tag>
                    <span class="text-sm text-ink-muted">{version_date(version, @today)}</span>
                  </div>
                  <.diff_list :if={version.diff} diff={version.diff} names={@names} class="mt-2" />
                  <p :if={!version.diff} class="mt-1 text-sm text-ink-muted">
                    {first_plan(version, @progress)}
                  </p>
                </:item>
              </.timeline>
            </section>
          </div>
      <% end %>
    </Layouts.app>
    """
  end
end
