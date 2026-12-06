defmodule Uform.LLM.Chaos do
  @moduledoc """
  An adapter that wraps the configured one and fails on purpose, per user, so
  the demo can show every coach call degrading. It is used only when
  `Uform.LLM.chaos_enabled?/0` (`UFORM_CHAOS=1`).

  The agent holds one fault per user id; a request is matched to its user by
  `request.user_id`. Faults are keyed per user, not per tab, so a second tab
  shows its old selection until it reloads. With `:none` (the default) the call goes to the real
  adapter. The facade's parse and deadline still apply, so each fault takes the same
  path a real failure would. Injected errors carry a `{:chaos, _}` detail and
  never melt the shared circuit.
  """

  use Agent

  @behaviour Uform.LLM

  alias Uform.LLM.{Error, Fake, Request, Response}

  @faults [:none, :timeout, :rate_limited, :overloaded, :malformed_json, :off_graph, :refusal]

  @type fault ::
          :none | :timeout | :rate_limited | :overloaded | :malformed_json | :off_graph | :refusal

  @doc "Starts the agent that holds each user's fault."
  @spec start_link(keyword()) :: Agent.on_start()
  def start_link(_opts), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "Every fault the panel can inject."
  @spec faults() :: [fault()]
  def faults, do: @faults

  @doc "Makes `user_id`'s next calls fail as `fault` (`:none` turns it off)."
  @spec put_fault(term(), fault()) :: :ok
  def put_fault(user_id, :none), do: Agent.update(__MODULE__, &Map.delete(&1, user_id))

  def put_fault(user_id, fault) when fault in @faults,
    do: Agent.update(__MODULE__, &Map.put(&1, user_id, fault))

  @doc "The fault set for `user_id`, `:none` when there is none."
  @spec fault(term()) :: fault()
  def fault(user_id), do: Agent.get(__MODULE__, &Map.get(&1, user_id, :none))

  @impl Uform.LLM
  @spec complete(Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
  def complete(%Request{user_id: user_id} = request) do
    case fault(user_id) do
      :none ->
        inner().complete(request)

      :timeout ->
        receive do: (:never -> :ok)

      :rate_limited ->
        {:error, Error.new(:rate_limited, detail: {:chaos, {429, "rate_limit_error"}})}

      :overloaded ->
        {:error, Error.new(:overloaded, detail: {:chaos, {529, "overloaded_error"}})}

      :malformed_json ->
        malformed()

      :refusal ->
        refusal()

      :off_graph ->
        off_graph(request)
    end
  end

  defp inner, do: :uform |> Application.get_env(:llm, []) |> Keyword.fetch!(:adapter)

  defp malformed do
    Response.from_api(%{
      "model" => "chaos",
      "stop_reason" => "end_turn",
      "content" => [%{"type" => "text", "text" => ~s({"carries_over": [)}]
    })
  end

  defp refusal do
    Response.from_api(%{
      "model" => "chaos",
      "stop_reason" => "refusal",
      "stop_details" => %{"category" => "chaos"},
      "content" => []
    })
  end

  # The kind's fixture with its skill keys swapped for one the catalog lacks.
  defp off_graph(%Request{kind: kind} = request)
       when kind in [:interpret_goal, :transfer_notes] do
    with {:ok, %Response{json: json} = response} <- Fake.complete(request) do
      {:ok, %{response | json: swap_keys(kind, json), input_tokens: 0, output_tokens: 0}}
    end
  end

  defp off_graph(_request), do: malformed()

  @off_graph "cobol-on-mars"

  defp swap_keys(:interpret_goal, json),
    do: Map.update(json, "skills", [], &Enum.map(&1, fn s -> Map.put(s, "key", @off_graph) end))

  defp swap_keys(:transfer_notes, json),
    do:
      Map.update(
        json,
        "carries_over",
        [],
        &Enum.map(&1, fn c -> Map.put(c, "from", @off_graph) end)
      )
end
