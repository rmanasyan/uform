defmodule UformWeb.SessionCards do
  @moduledoc """
  What Today's session card shows, and which coach calls it still needs.
  Pure: steps, maps and results in, plain data out. `UformWeb.TodayLive`
  runs the calls and renders `UformWeb.UformComponents.session_card/1` with
  what `view/6` gives.

  A step's sessions map onto its topic list (`Uform.Planning.Syllabus`):
  the minutes already studied give the session number, the topic list
  fitted to the step's session count gives the topic, the card and the
  batch of cards that holds it.

  Today keeps three maps, each holding only what this page has seen happen:

    * `syllabi`, `%{step_id => state}`: topic lists asked for here;
    * `cards`, `%{{step_id, "topic.batch"} => state}`: batches asked for here;
    * `answers`, `%{{step_id, topic, card} => index}`: picks made here.

  A state is `UformWeb.CoachCalls`'s: a `Uform.Coach.Result`, `:loading`, or
  `{:loading, result}`. Anything not in a map is read from what's stored on
  the step itself (`Uform.Coach.cached_syllabus/1`, `cached_cards/3`, its
  `"answers"`), which every load re-reads, so nothing stored is copied into
  them. A map's entry wins over the stored one, except for an answer: the
  first pick stands, so a stored one wins.
  """

  alias Uform.Coach
  alias Uform.Coach.{Fallback, Result, StepSyllabus, TopicCards}
  alias Uform.Paths.PathStep
  alias Uform.Planning.Syllabus

  @typedoc "A call `wanted/7` asks Today to start."
  @type want ::
          {:syllabus, Ecto.UUID.t()}
          | {:cards, Ecto.UUID.t(), non_neg_integer(), non_neg_integer()}

  @typedoc "The `session_card/1` assigns for one session."
  @type view :: %{
          slot: Syllabus.slot(),
          topic_title: String.t(),
          topic_count: pos_integer(),
          card: %TopicCards.Card{} | nil,
          picked: non_neg_integer() | nil,
          tally: %{right: non_neg_integer(), answered: non_neg_integer()},
          result: Result.t() | nil
        }

  @doc """
  The card for the session `step` is on, with `remaining` minutes still to
  study at `session_minutes` a session, as `session_card/1` assigns:

    * `slot`, `topic_title` and `topic_count`: where the session sits;
    * `card`: its card, or `nil` while its batch is on its way;
    * `picked`: the learner's pick for it, if any;
    * `tally`: the topic's answers so far;
    * `result`: where the card came from, for the badge: its batch's result,
      or the topic list's when that is a fallback (whose cards are the
      standard session, `Uform.Coach.Fallback.cards/3`).

  `:loading` while the step has no topic list yet.
  """
  @spec view(PathStep.t(), non_neg_integer(), pos_integer(), map(), map(), map()) ::
          view() | :loading
  def view(%PathStep{} = step, remaining, session_minutes, syllabi, cards, answers) do
    case syllabus(step, syllabi) do
      %Result{} = syllabus ->
        topics = topics(step, session_minutes, syllabus)
        slot = slot(step, remaining, session_minutes, topics)
        topic = Enum.at(topics, slot.topic)
        {result, card} = card(step, slot, topic, syllabus, cards)

        %{
          slot: slot,
          topic_title: topic.title,
          topic_count: length(topics),
          card: card,
          picked: answer(step, slot.topic, slot.card, answers),
          tally: tally(step, slot, cards, answers),
          result: result
        }

      nil ->
        :loading
    end
  end

  @doc """
  The calls still needed to show the current session and to have the next
  one ready, in order:

    1. the current step's topic list;
    2. the batch holding its current card;
    3. the batch after it (`Uform.Planning.Syllabus.next_batch/2`);
    4. the next step's topic list;
    5. the batch holding the next step's current card.

  A topic list is wanted when it is absent: in no map and not stored on the
  step. A batch is wanted when it is absent and its step's topic list is
  known and the coach's: a fallback list's cards are the standard session,
  so nothing is asked for them. Anything on its way is absent from neither.
  """
  @spec wanted(
          PathStep.t(),
          non_neg_integer(),
          PathStep.t() | nil,
          non_neg_integer() | nil,
          pos_integer(),
          map(),
          map()
        ) :: [want()]
  def wanted(current, current_remaining, next, next_remaining, session_minutes, syllabi, cards) do
    current_wants =
      step_wants(current, current_remaining, session_minutes, syllabi, cards, &batch_and_next/2)

    next_wants =
      if next,
        do: step_wants(next, next_remaining, session_minutes, syllabi, cards, &batch_only/2),
        else: []

    current_wants ++ next_wants
  end

  @doc """
  The pick `params` ask for (`pick_choice`'s, as strings), when they are for
  `view`'s card on step `step_id`: `{:ok, topic, card, index}`. Anything else
  is `:ignore`: another step, a card that isn't the current one (a page that
  moved on), an index that isn't a non-negative integer, a card with no
  check, or one already answered here.
  """
  @spec pick(view() | :loading, Ecto.UUID.t(), map()) ::
          {:ok, non_neg_integer(), non_neg_integer(), non_neg_integer()} | :ignore
  def pick(
        %{slot: %{topic: topic, card: card}, card: %{check: %{}}, picked: nil},
        step_id,
        %{"step" => step_id, "topic" => topic_param, "card" => card_param, "index" => index}
      ) do
    with {:ok, ^topic} <- count(topic_param),
         {:ok, ^card} <- count(card_param),
         {:ok, index} <- count(index) do
      {:ok, topic, card, index}
    else
      _ -> :ignore
    end
  end

  def pick(_view, _step_id, _params), do: :ignore

  @doc "The topic and batch of a batch key (`Uform.Planning.Syllabus.batch_key/2`)."
  @spec batch_of(String.t()) :: {non_neg_integer(), non_neg_integer()}
  def batch_of(key) when is_binary(key) do
    [topic, batch] = String.split(key, ".")
    {String.to_integer(topic), String.to_integer(batch)}
  end

  ## What each step wants

  defp step_wants(step, remaining, session_minutes, syllabi, cards, batches) do
    case {syllabus(step, syllabi), Map.has_key?(syllabi, step.id)} do
      {nil, false} ->
        [{:syllabus, step.id}]

      {%Result{status: status} = syllabus, _known} when status != :fallback ->
        topics = topics(step, session_minutes, syllabus)
        slot = slot(step, remaining, session_minutes, topics)

        for {topic, batch} <- batches.(topics, slot),
            absent?(step, topic, batch, cards),
            do: {:cards, step.id, topic, batch}

      _loading_or_fallback ->
        []
    end
  end

  defp batch_and_next(topics, slot) do
    sessions = Enum.map(topics, & &1.sessions)
    [{slot.topic, slot.batch} | List.wrap(Syllabus.next_batch(sessions, slot))]
  end

  defp batch_only(_topics, slot), do: [{slot.topic, slot.batch}]

  defp absent?(step, topic, batch, cards) do
    not Map.has_key?(cards, {step.id, Syllabus.batch_key(topic, batch)}) and
      Coach.cached_cards(step, topic, batch) == nil
  end

  ## Where the session sits

  # The step's topic list: this page's call, else the stored one; nil while
  # it's on its way or unknown.
  defp syllabus(%PathStep{id: id} = step, syllabi) do
    case Map.fetch(syllabi, id) do
      {:ok, state} -> shown(state)
      :error -> Coach.cached_syllabus(step)
    end
  end

  # A batch's result: this page's call, else the stored batch.
  defp batch(%PathStep{id: id} = step, topic, batch, cards) do
    case Map.fetch(cards, {id, Syllabus.batch_key(topic, batch)}) do
      {:ok, state} -> shown(state)
      :error -> Coach.cached_cards(step, topic, batch)
    end
  end

  defp shown(%Result{} = result), do: result
  defp shown({:loading, %Result{} = previous}), do: previous
  defp shown(_loading), do: nil

  defp topics(step, session_minutes, %Result{value: %StepSyllabus{topics: topics}}),
    do: Syllabus.normalize(topics, Syllabus.total_sessions(step.est_minutes, session_minutes))

  defp slot(step, remaining, session_minutes, topics) do
    session = Syllabus.session_no(step.est_minutes, remaining, session_minutes)
    topics |> Enum.map(& &1.sessions) |> Syllabus.locate(session)
  end

  ## The card

  defp card(step, slot, topic, %Result{status: :fallback} = syllabus, _cards),
    do: {syllabus, standard_card(step, slot, topic)}

  defp card(step, slot, topic, _syllabus, cards) do
    case batch(step, slot.topic, slot.batch, cards) do
      %Result{value: %TopicCards{cards: batch}} = result ->
        case Enum.at(batch, slot.in_batch) do
          nil -> {%Result{status: :fallback}, standard_card(step, slot, topic)}
          card -> {result, card}
        end

      nil ->
        {nil, nil}
    end
  end

  # A batch stored for another session length can be short of the card now
  # dealt to it; that session is the standard one.
  defp standard_card(step, slot, topic) do
    kinds = Syllabus.kinds(slot.topic_sessions, slot.batch)
    step |> Fallback.cards(topic, kinds) |> Map.fetch!(:cards) |> Enum.at(slot.in_batch)
  end

  ## Answers

  defp answer(step, topic, card, answers) do
    stored = get_in(step.coach || %{}, ["answers", "#{topic}.#{card}"])
    if is_integer(stored), do: stored, else: Map.get(answers, {step.id, topic, card})
  end

  # Right out of answered, over the topic's cards whose check is known.
  defp tally(step, %{topic: topic, topic_sessions: sessions}, cards, answers) do
    marks =
      for card <- 0..(sessions - 1)//1,
          index <- [answer(step, topic, card, answers)],
          is_integer(index),
          %{answer: right} <- [check(step, topic, sessions, card, cards)],
          do: index == right

    %{right: Enum.count(marks, & &1), answered: length(marks)}
  end

  defp check(step, topic, sessions, card, cards) do
    %{batch: b, in_batch: i} = Syllabus.locate([sessions], card)

    with %Result{value: %TopicCards{cards: batch}} <- batch(step, topic, b, cards),
         %{check: %{} = check} <- Enum.at(batch, i) do
      check
    else
      _ -> nil
    end
  end

  defp count(text) when is_binary(text) do
    case Integer.parse(text) do
      {n, ""} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp count(_other), do: :error
end
