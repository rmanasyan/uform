defmodule UformWeb.PathComponents do
  @moduledoc """
  Path steps as the screens show them: `path_step/1` renders a stored
  `Uform.Paths.PathStep` as a `step_card`, and `step_state/2` says which
  card state a step is in. Used by the Path and Today screens.
  """
  use UformWeb, :html

  alias Uform.Paths.PathStep
  alias UformWeb.PlanText

  @doc """
  One stored step of the path: name, level change, estimate bar (with the
  time already studied when `remaining` is given), transfer saving and
  note, and why it's in the plan. A skipped step says why it was skipped
  (`UformWeb.PlanText.skipped_reason_parts/2`: you skipped it, or it's under
  the planner's threshold). `names` maps skill keys to names (see
  `UformWeb.PlanText.names/1`); `position` overrides the stored one, for a
  list numbered without skipped steps. `frame={false}` draws it as a row
  inside a surface that already frames it, `lead` as a screen's one lead
  step and `fold` as a scannable row of a long list (see `step_card/1`).
  """
  attr :id, :string, required: true
  attr :step, PathStep, required: true
  attr :names, :map, required: true
  attr :state, :atom, required: true, values: [:current, :pending, :done, :skipped]
  attr :remaining, :integer, default: nil, doc: "minutes left on a pending step"
  attr :position, :integer, default: nil
  attr :origin, :atom, default: :kit, doc: "where the skill comes from (`:kit`, `:added`, ...)"
  attr :lead, :boolean, default: false
  attr :fold, :boolean, default: false
  attr :frame, :boolean, default: true
  attr :scale_minutes, :integer, default: nil, doc: "a row's bar scale: the list's longest"
  attr :class, :any, default: nil
  slot :actions
  slot :extras, doc: "disclosure toggles beside \"Why this step\""
  slot :inner_block, doc: "extra content under the step's text, e.g. coach notes"

  def path_step(assigns) do
    step = assigns.step

    assigns =
      assign(assigns,
        progress: progress(step, assigns.remaining),
        transfer_from:
          step.transfer_from && PlanText.skill_name(assigns.names, step.transfer_from),
        reasons: PlanText.reasons(step.reasons, assigns.names, step.importance),
        skip_reason: skip_reason(assigns.state, step, assigns.names)
      )

    ~H"""
    <.step_card
      id={@id}
      position={@position || @step.position}
      name={@step.name}
      from={@step.from_level}
      to={@step.to_level}
      minutes={@step.est_minutes}
      base_minutes={@step.base_minutes}
      progress={@progress}
      discount={@step.discount}
      transfer_from={@transfer_from}
      transfer_note={@step.transfer_note}
      experience_factor={@step.experience_factor}
      reasons={@reasons}
      importance={@step.importance}
      origin={@origin}
      state={@state}
      skip_reason={@skip_reason}
      lead={@lead}
      fold={@fold}
      frame={@frame}
      scale_minutes={@scale_minutes}
      class={@class}
    >
      <:actions :if={@actions != []}>{render_slot(@actions)}</:actions>
      <:extras :if={@extras != []}>{render_slot(@extras)}</:extras>
      {render_slot(@inner_block)}
    </.step_card>
    """
  end

  defp skip_reason(:skipped, step, names), do: PlanText.skipped_reason_parts(step, names)
  defp skip_reason(_state, _step, _names), do: nil

  defp progress(_step, nil), do: 0
  defp progress(%PathStep{est_minutes: est}, remaining), do: max(est - remaining, 0)

  @doc """
  The `step_card` state of `step`: `:done` and `:skipped` follow its status;
  a pending step is `:current` when its id is `next_step_id` (the first
  pending step, see `Uform.Paths.Progress`), otherwise `:pending`.
  """
  @spec step_state(PathStep.t(), Ecto.UUID.t() | nil) :: :current | :pending | :done | :skipped
  def step_state(%PathStep{status: :done}, _next_step_id), do: :done
  def step_state(%PathStep{status: :skipped}, _next_step_id), do: :skipped
  def step_state(%PathStep{id: id}, id) when is_binary(id), do: :current
  def step_state(%PathStep{}, _next_step_id), do: :pending
end
