defmodule UformWeb.LLMDashboardPage do
  @moduledoc """
  A LiveDashboard page for the app's LLM calls: today's calls, failures, tokens
  against the daily budget and average latency, without the chaos panel's
  injected faults, then a table of recent calls, those included.

  It reads `Uform.LLM.Usage` only, never the Repo, and shows no user ids. Dev
  only: the router mounts the dashboard under the dev routes.
  """

  use Phoenix.LiveDashboard.PageBuilder

  alias Uform.LLM.Usage

  @impl true
  def menu_link(_session, _capabilities), do: {:ok, "LLM"}

  @impl true
  def mount(_params, _session, socket), do: {:ok, assign_summary(socket)}

  @impl true
  def handle_refresh(socket), do: {:noreply, assign_summary(socket)}

  @impl true
  def render(assigns) do
    ~H"""
    <.row>
      <:col>
        <.fields_card
          title="Today (UTC), chaos left out"
          fields={[
            {"Calls", @summary.calls},
            {"Failures", @summary.failures},
            {"Tokens", tokens_text(@summary, @budget)},
            {"Average latency", latency_text(@summary.avg_latency_ms)}
          ]}
        />
      </:col>
    </.row>
    <.live_table
      id="llm-calls-table"
      dom_id="llm-calls-table"
      page={@page}
      title="Recent calls"
      row_fetcher={&fetch_calls/2}
      rows_name="calls"
      default_sort_by={:inserted_at}
      search={false}
    >
      <:col field={:inserted_at} header="Time" sortable={:desc} />
      <:col field={:kind} sortable={:asc} />
      <:col field={:model} />
      <:col field={:outcome} sortable={:asc} />
      <:col field={:error_reason} header="Reason" sortable={:asc} />
      <:col field={:latency_ms} header="Latency (ms)" text_align="right" sortable={:desc} />
      <:col field={:input_tokens} header="Input tokens" text_align="right" sortable={:desc} />
      <:col field={:output_tokens} header="Output tokens" text_align="right" sortable={:desc} />
    </.live_table>
    """
  end

  @doc """
  The row fetcher for the table: `{rows, total}` for `params.limit`, sorted by
  `params.sort_by` and `params.sort_dir`. Rows carry no user id.
  """
  @spec fetch_calls(map(), node()) :: {[map()], non_neg_integer()}
  def fetch_calls(params, _node) do
    {calls, total} =
      Usage.list_calls(
        limit: params.limit,
        sort_by: params.sort_by,
        sort_dir: params.sort_dir
      )

    {Enum.map(calls, &to_row/1), total}
  end

  defp to_row(call) do
    %{
      kind: call.kind,
      model: call.model,
      outcome: call.outcome,
      error_reason: call.error_reason,
      latency_ms: call.latency_ms,
      input_tokens: call.input_tokens,
      output_tokens: call.output_tokens,
      inserted_at: call.inserted_at
    }
  end

  defp assign_summary(socket) do
    socket
    |> assign(:summary, Usage.summary(Date.utc_today()))
    |> assign(
      :budget,
      :uform |> Application.get_env(:llm, []) |> Keyword.get(:daily_token_budget)
    )
  end

  defp tokens_text(summary, budget) do
    used = summary.input_tokens + summary.output_tokens
    if is_integer(budget), do: "#{used} of #{budget}", else: "#{used}"
  end

  defp latency_text(nil), do: "none yet"
  defp latency_text(ms), do: "#{ms} ms"
end
