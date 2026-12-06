defmodule Uform.Planning.Syllabus do
  @moduledoc """
  Maps a step's study sessions to topics, cards and batches.

  A step of `total` sessions is split into topics; each topic has one card per
  session, and its cards are dealt in batches of at most four. Pure: plain
  lists and maps in, plain data out.
  """

  @max_topics 12
  @max_batch 4

  @type kind :: :try | :practise | :use
  @type slot :: %{
          topic: non_neg_integer(),
          card: non_neg_integer(),
          batch: non_neg_integer(),
          in_batch: non_neg_integer(),
          kind: kind(),
          topic_sessions: pos_integer(),
          total: pos_integer()
        }

  @doc """
  The number of sessions a step of `est_minutes` takes, never less than one.
  """
  @spec total_sessions(non_neg_integer(), pos_integer()) :: pos_integer()
  def total_sessions(est_minutes, session_minutes) do
    max(ceil_div(est_minutes, session_minutes), 1)
  end

  @doc """
  Fits `topics` (maps or structs with a positive `:sessions` weight) to exactly
  `total` sessions.

  At most `min(12, total)` topics are kept, by merging the adjacent pair with
  the smallest combined weight (the leftmost pair on a tie); a merged topic
  keeps the first topic's other keys. The weights are then rescaled with
  largest-remainder rounding so each topic has at least one session and the
  sum is `total`. When the one-session minimum overshoots `total`, the largest
  topics (leftmost on a tie) give sessions back.
  """
  @spec normalize([map()], pos_integer()) :: [map()]
  def normalize([], _total), do: []

  def normalize(topics, total) do
    topics |> merge(min(@max_topics, total)) |> rescale(total)
  end

  @doc """
  The batch sizes of a topic with `topic_sessions` cards: `ceil(n / 4)` batches
  as even as possible, larger first.
  """
  @spec batches(pos_integer()) :: [pos_integer()]
  def batches(topic_sessions) do
    count = ceil_div(topic_sessions, @max_batch)
    base = div(topic_sessions, count)
    extra = rem(topic_sessions, count)
    for i <- 0..(count - 1), do: if(i < extra, do: base + 1, else: base)
  end

  @doc """
  Where session number `session_no` (from 0) falls in a syllabus whose topics
  have `sessions` cards each. A number at or past the end pins to the last card.

  The first card of a topic is a `:try`, the last card of a topic with two or
  more sessions is a `:use`, every other card is a `:practise`.
  """
  @spec locate([pos_integer()], non_neg_integer()) :: slot()
  def locate(sessions, session_no) do
    total = Enum.sum(sessions)
    {topic, card, topic_sessions} = find_topic(sessions, min(session_no, total - 1), 0)
    {batch, in_batch} = find_batch(batches(topic_sessions), card, 0)

    %{
      topic: topic,
      card: card,
      batch: batch,
      in_batch: in_batch,
      kind: kind(card, topic_sessions),
      topic_sessions: topic_sessions,
      total: total
    }
  end

  @doc """
  The kinds of the cards in batch `batch` of a topic with `topic_sessions` cards,
  in order.
  """
  @spec kinds(pos_integer(), non_neg_integer()) :: [kind()]
  def kinds(topic_sessions, batch) do
    first = first_card(topic_sessions, batch)
    size = topic_sessions |> batches() |> Enum.at(batch)

    for card <- first..(first + size - 1)//1, do: kind(card, topic_sessions)
  end

  @doc """
  The card (from 0, in its topic) that batch `batch` of a topic with
  `topic_sessions` cards starts at.
  """
  @spec first_card(pos_integer(), non_neg_integer()) :: non_neg_integer()
  def first_card(topic_sessions, batch) do
    topic_sessions |> batches() |> Enum.take(batch) |> Enum.sum()
  end

  @doc """
  The batch after the one holding `slot`: the next in its topic, else batch 0 of
  the next topic, else `nil`.
  """
  @spec next_batch([pos_integer()], slot()) :: {non_neg_integer(), non_neg_integer()} | nil
  def next_batch(sessions, %{topic: topic, batch: batch, topic_sessions: topic_sessions}) do
    cond do
      batch + 1 < length(batches(topic_sessions)) -> {topic, batch + 1}
      topic + 1 < length(sessions) -> {topic + 1, 0}
      true -> nil
    end
  end

  @doc "The string key of a batch, for caching its cards."
  @spec batch_key(non_neg_integer(), non_neg_integer()) :: String.t()
  def batch_key(topic, batch), do: "#{topic}.#{batch}"

  @doc """
  How many whole sessions of a step have been studied, from its estimate and the
  minutes still remaining.
  """
  @spec session_no(non_neg_integer(), non_neg_integer(), pos_integer()) :: non_neg_integer()
  def session_no(est_minutes, remaining_minutes, session_minutes) do
    div(max(est_minutes - remaining_minutes, 0), session_minutes)
  end

  defp ceil_div(a, b), do: div(a + b - 1, b)

  defp kind(0, _topic_sessions), do: :try
  defp kind(card, topic_sessions) when card == topic_sessions - 1, do: :use
  defp kind(_card, _topic_sessions), do: :practise

  defp find_topic([n | _], session_no, topic) when session_no < n, do: {topic, session_no, n}
  defp find_topic([n | rest], session_no, topic), do: find_topic(rest, session_no - n, topic + 1)

  defp find_batch([size | _], card, batch) when card < size, do: {batch, card}
  defp find_batch([size | rest], card, batch), do: find_batch(rest, card - size, batch + 1)

  defp merge(topics, max) when length(topics) <= max, do: topics

  defp merge(topics, max) do
    {_sum, at} =
      topics
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index()
      |> Enum.map(fn {[a, b], i} -> {a.sessions + b.sessions, i} end)
      |> Enum.min()

    {before, [a, b | rest]} = Enum.split(topics, at)
    merge(before ++ [%{a | sessions: a.sessions + b.sessions} | rest], max)
  end

  defp rescale(topics, total) do
    weight = topics |> Enum.map(& &1.sessions) |> Enum.sum()

    shares =
      Enum.map(topics, fn t ->
        {div(t.sessions * total, weight), rem(t.sessions * total, weight)}
      end)

    base = Enum.map(shares, fn {floor, _} -> max(floor, 1) end)
    remainders = Enum.map(shares, fn {_, rest} -> rest end)

    counts = fit(base, remainders, total - Enum.sum(base))
    Enum.zip_with(topics, counts, fn t, n -> %{t | sessions: n} end)
  end

  # Hands out `missing` sessions to the largest remainders (leftmost on ties).
  defp fit(counts, remainders, missing) when missing > 0 do
    order =
      remainders
      |> Enum.with_index()
      |> Enum.sort_by(fn {rest, i} -> {-rest, i} end)
      |> Enum.map(&elem(&1, 1))
      |> Enum.take(missing)

    Enum.reduce(order, counts, fn i, acc -> List.update_at(acc, i, &(&1 + 1)) end)
  end

  # Takes back `-missing` sessions from the largest topics (leftmost on ties).
  defp fit(counts, _remainders, 0), do: counts

  defp fit(counts, remainders, missing) do
    {_, i} = counts |> Enum.with_index() |> Enum.max_by(fn {n, i} -> {n, -i} end)
    fit(List.update_at(counts, i, &(&1 - 1)), remainders, missing + 1)
  end
end
