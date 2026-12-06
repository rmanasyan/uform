defmodule Uform.LLM.Usage do
  @moduledoc """
  The app's own LLM spend: the `llm_calls` log and what the budget and the dev
  dashboard read from it.

  This is the one module outside a context that touches the Repo. It holds the
  app's usage, not user data, and is read only by `Uform.LLM` and the dashboard.
  """

  import Ecto.Query

  alias Uform.LLM.Call
  alias Uform.Repo

  @type summary :: %{
          calls: non_neg_integer(),
          failures: non_neg_integer(),
          by_reason: %{atom() => non_neg_integer()},
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          avg_latency_ms: non_neg_integer() | nil
        }

  @doc "Writes one call row."
  @spec record(map()) :: {:ok, Call.t()} | {:error, Ecto.Changeset.t()}
  def record(attrs) do
    %Call{} |> Call.changeset(attrs) |> Repo.insert()
  end

  @doc "Input plus output tokens of the rows inserted on `date` (UTC)."
  @spec tokens_on(Date.t()) :: non_neg_integer()
  def tokens_on(%Date{} = date) do
    Repo.one(
      from c in on_day(date),
        select: coalesce(sum(c.input_tokens), 0) + coalesce(sum(c.output_tokens), 0)
    )
    |> to_int()
  end

  @doc """
  Counts, failures by reason, tokens and average latency for `date` (UTC).
  Faults injected by the chaos panel (`model: "chaos"`) aren't the app's
  traffic and are left out; `list_calls/1` still lists them.
  """
  @spec summary(Date.t()) :: summary()
  def summary(%Date{} = date) do
    day = date |> on_day() |> real()

    totals =
      Repo.one(
        from c in day,
          select: %{
            calls: count(c.id),
            failures: count(c.id) |> filter(c.outcome == :error),
            input_tokens: coalesce(sum(c.input_tokens), 0),
            output_tokens: coalesce(sum(c.output_tokens), 0),
            avg: avg(c.latency_ms)
          }
      )

    by_reason =
      from(c in day,
        where: not is_nil(c.error_reason),
        group_by: c.error_reason,
        select: {c.error_reason, count(c.id)}
      )
      |> Repo.all()
      |> Map.new()

    %{
      calls: totals.calls,
      failures: totals.failures,
      by_reason: by_reason,
      input_tokens: to_int(totals.input_tokens),
      output_tokens: to_int(totals.output_tokens),
      avg_latency_ms: totals.avg && totals.avg |> to_float() |> round()
    }
  end

  @doc "The latest `limit` calls, newest first."
  @spec recent(pos_integer()) :: [Call.t()]
  def recent(limit) when is_integer(limit) and limit > 0 do
    Repo.all(from c in Call, order_by: [desc: c.inserted_at, desc: c.id], limit: ^limit)
  end

  @sort_columns ~w(kind model outcome error_reason latency_ms input_tokens output_tokens inserted_at)a

  @doc """
  A page of calls and the total row count, for the dev dashboard.

  Options: `:limit` (default 50), `:sort_by` (one of the call columns, else
  `:inserted_at`) and `:sort_dir` (`:asc` or `:desc`, default `:desc`). The sort
  column is whitelisted, so a value from a URL is never turned into a field.
  """
  @spec list_calls(keyword()) :: {[Call.t()], non_neg_integer()}
  def list_calls(opts \\ []) do
    limit = opts |> Keyword.get(:limit, 50) |> max(1)
    column = if opts[:sort_by] in @sort_columns, do: opts[:sort_by], else: :inserted_at
    dir = if opts[:sort_dir] == :asc, do: :asc, else: :desc

    calls =
      Repo.all(
        from c in Call,
          order_by: [{^dir, field(c, ^column)}, {^dir, c.id}],
          limit: ^limit
      )

    {calls, Repo.aggregate(Call, :count)}
  end

  defp on_day(date) do
    from_dt = DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    to_dt = DateTime.add(from_dt, 1, :day)
    from c in Call, where: c.inserted_at >= ^from_dt and c.inserted_at < ^to_dt
  end

  # Without the chaos panel's rows. A bare `!=` would drop rows with no model
  # too, since SQL compares NULL to nothing.
  defp real(query), do: from(c in query, where: is_nil(c.model) or c.model != "chaos")

  defp to_int(%Decimal{} = d), do: Decimal.to_integer(d)
  defp to_int(n) when is_integer(n), do: n

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(n), do: n
end
