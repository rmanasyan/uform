defmodule Uform.Coach.TopicCards do
  @moduledoc """
  One batch of up to four session cards for one topic. Each card is an idea, a
  hands-on task, an optional doc link and a multiple-choice check.

  `parse/2` validates the decoded JSON and clamps what can be clamped (text
  lengths, surplus cards and choices, links off the allow-list); it rejects
  what can't be trusted (too few cards, a blank idea or task, a check with
  fewer than three choices or with duplicates, an answer that points at no
  kept choice). Code, not the
  model, sets each card's `kind` (by position) and shuffles the choices, so the
  right answer doesn't favour one slot.

  The schema has no nulls: "no link" is `doc_url: ""`. `check` is nil only in a
  fallback card built by code.

  A batch also says where it was dealt, so a card is never read for a place
  it wasn't written for once the topic is cut differently (a new session
  length, a replan): `first`, the card in the topic its first card is, and
  `topic`, the topic's title. Code sets both (`Uform.Coach.topic_cards/4`);
  they are nil after `parse/2` and on a batch stored before they existed.
  `card_at/4` reads a card through them.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Uform.Coach.{DocLinks, Schema, Text}

  @caps %{idea: 180, task: 260, question: 140, choice: 80, why: 180, choices: 4, min_choices: 3}
  @merge 1_000_000_000

  @primary_key false
  embedded_schema do
    field :first, :integer
    field :topic, :string

    embeds_many :cards, Card, primary_key: false do
      field :kind, Ecto.Enum, values: [:try, :practise, :use]
      field :idea, :string
      field :task, :string
      field :doc_url, :string, default: ""

      embeds_one :check, Check, primary_key: false do
        field :question, :string
        field :choices, {:array, :string}, default: []
        field :answer, :integer
        field :why, :string
      end
    end
  end

  @type t :: %__MODULE__{
          cards: [map()],
          first: non_neg_integer() | nil,
          topic: String.t() | nil
        }

  @doc """
  The JSON schema the model's answer must fit. Properties go out in order
  (`Uform.Coach.Schema.object/1`): idea, task and link, then the check with its
  question, choices, answer and why. There is no `kind`: code assigns it.
  """
  @spec json_schema() :: map()
  def json_schema do
    check =
      Schema.object([
        {"question", %{"type" => "string"}},
        {"choices", %{"type" => "array", "items" => %{"type" => "string"}}},
        {"answer", %{"type" => "integer"}},
        {"why", %{"type" => "string"}}
      ])

    card =
      Schema.object([
        {"idea", %{"type" => "string"}},
        {"task", %{"type" => "string"}},
        {"doc_url", %{"type" => "string"}},
        {"check", check}
      ])

    Schema.object([{"cards", %{"type" => "array", "items" => card}}])
  end

  @doc """
  Clamps and validates the decoded answer. `kinds` are the kinds of the cards
  asked for, in order: fewer cards than that is an error, more are trimmed,
  and card `n` gets `Enum.at(kinds, n)`.
  """
  @spec parse(term(), [:try | :practise | :use]) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def parse(%{} = json, kinds) when is_list(kinds) do
    cards = clamp(json["cards"], kinds)

    %__MODULE__{}
    |> cast(%{"cards" => cards}, [])
    |> check_count(cards, kinds)
    |> cast_embed(:cards, required: true, with: &card_changeset/2)
    |> apply_action(:validate)
  end

  def parse(_other, _kinds) do
    {:error, %__MODULE__{} |> change() |> add_error(:base, "is not an object")}
  end

  @doc """
  Reorders every card's choices with `seed` and moves `answer` with its choice.
  The same seed always gives the same result. A card without a check is left as
  it is.
  """
  @spec shuffle_choices(t(), integer()) :: t()
  def shuffle_choices(%__MODULE__{cards: cards} = value, seed) when is_integer(seed) do
    state = :rand.seed_s(:exsss, {seed, 1, 2})
    {cards, _state} = Enum.map_reduce(cards, state, &shuffle_card/2)
    %{value | cards: cards}
  end

  @doc ~S|A JSON-safe map with string keys, for storing in `coach["cards"][key]`.|
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{cards: cards, first: first, topic: topic}) do
    %{
      "first" => first,
      "topic" => topic,
      "cards" =>
        for c <- cards do
          %{
            "kind" => Atom.to_string(c.kind),
            "idea" => c.idea,
            "task" => c.task,
            "doc_url" => c.doc_url,
            "check" => check_map(c.check)
          }
        end
    }
  end

  @doc """
  Rebuilds cards from a stored map, unchecked. A stored map was valid when it
  was saved; missing keys fall back to empty values (`first` and `topic` to
  nil).
  """
  @spec load(map()) :: t()
  def load(%{} = map) do
    %__MODULE__{
      first: if(is_integer(map["first"]), do: map["first"]),
      topic: if(is_binary(map["topic"]), do: map["topic"]),
      cards:
        for c <- list(map["cards"]) do
          struct!(__MODULE__.Card,
            kind: kind(c["kind"]),
            idea: c["idea"],
            task: c["task"],
            doc_url: c["doc_url"] || "",
            check: load_check(c["check"])
          )
        end
    }
  end

  @doc """
  Card `card` (from 0, in its topic) of the topic titled `title`, from this
  batch:

    * `{:ok, card}` when the batch holds it: it was dealt for that topic and
      from `first` to `first + length - 1`;
    * `:not_dealt` when it was dealt for another topic or other cards;
    * `:short` for a batch stored before `first` existed, read as it always
      was, at `in_batch` (the card's place in its batch as the topic is cut
      now), when it has nothing there.
  """
  @spec card_at(t(), String.t(), non_neg_integer(), non_neg_integer()) ::
          {:ok, map()} | :not_dealt | :short
  def card_at(%__MODULE__{first: nil, cards: cards}, _title, _card, in_batch) do
    case Enum.at(cards, in_batch) do
      nil -> :short
      found -> {:ok, found}
    end
  end

  def card_at(%__MODULE__{first: first, topic: topic, cards: cards}, title, card, _in_batch) do
    if topic == title and card >= first and card < first + length(cards),
      do: {:ok, Enum.at(cards, card - first)},
      else: :not_dealt
  end

  @doc """
  Whether this batch was dealt for the topic titled `title`. A batch stored
  before batches were placed is taken as its key's topic's.
  """
  @spec for_topic?(t(), String.t()) :: boolean()
  def for_topic?(%__MODULE__{first: nil}, _title), do: true
  def for_topic?(%__MODULE__{topic: topic}, title), do: topic == title

  defp check_map(nil), do: nil

  defp check_map(check) do
    %{
      "question" => check.question,
      "choices" => check.choices,
      "answer" => check.answer,
      "why" => check.why
    }
  end

  defp load_check(%{} = check) do
    struct!(__MODULE__.Card.Check,
      question: check["question"],
      choices: list(check["choices"]),
      answer: check["answer"],
      why: check["why"]
    )
  end

  defp load_check(_), do: nil

  defp kind(value) when is_binary(value) do
    Enum.find([:try, :practise, :use], :practise, &(Atom.to_string(&1) == value))
  end

  defp kind(_), do: :practise

  defp list(value) when is_list(value), do: value
  defp list(_), do: []

  defp shuffle_card(%{check: nil} = card, state), do: {card, state}

  defp shuffle_card(%{check: check} = card, state) do
    {keyed, state} =
      check.choices
      |> Enum.with_index()
      |> Enum.map_reduce(state, fn {text, index}, st ->
        {key, st} = :rand.uniform_s(@merge, st)
        {{key, index, text}, st}
      end)

    sorted = Enum.sort(keyed)
    choices = Enum.map(sorted, fn {_key, _index, text} -> text end)
    answer = Enum.find_index(sorted, fn {_key, index, _text} -> index == check.answer end)

    {%{card | check: %{check | choices: choices, answer: answer || check.answer}}, state}
  end

  defp check_count(changeset, cards, kinds) do
    if length(cards) < length(kinds) do
      add_error(changeset, :cards, "has fewer cards than asked for")
    else
      changeset
    end
  end

  # A blank idea or task casts to nil, so it fails `validate_required`; only
  # `doc_url` keeps "" (no link).
  defp card_changeset(card, params) do
    card
    |> cast(params, [:kind, :idea, :task])
    |> cast(params, [:doc_url], empty_values: [])
    |> validate_required([:kind, :idea, :task])
    |> cast_embed(:check, required: true, with: &check_changeset/2)
  end

  defp check_changeset(check, params) do
    check
    |> cast(params, [:question, :choices, :answer, :why])
    |> validate_required([:question, :choices, :answer, :why])
    |> validate_length(:choices, min: @caps.min_choices, max: @caps.choices)
    |> validate_distinct_choices()
    |> validate_answer()
  end

  defp validate_distinct_choices(changeset) do
    validate_change(changeset, :choices, fn :choices, choices ->
      folded = Enum.map(choices, &(&1 |> String.trim() |> String.downcase()))

      if length(Enum.uniq(folded)) == length(folded),
        do: [],
        else: [choices: "has duplicate choices"]
    end)
  end

  defp validate_answer(changeset) do
    count = length(get_field(changeset, :choices) || [])

    validate_number(changeset, :answer,
      greater_than_or_equal_to: 0,
      less_than: max(count, 1),
      message: "does not point at a choice"
    )
  end

  defp clamp(cards, kinds) do
    cards
    |> maps()
    |> Enum.zip(kinds)
    |> Enum.map(fn {card, kind} ->
      %{
        "kind" => Atom.to_string(kind),
        "idea" => text(card["idea"], @caps.idea),
        "task" => text(card["task"], @caps.task),
        "doc_url" => doc_url(card["doc_url"]),
        "check" => check(card["check"])
      }
    end)
  end

  defp check(%{} = check) do
    {choices, answer} = choices(check["choices"], check["answer"])

    %{
      "question" => text(check["question"], @caps.question),
      "choices" => choices,
      "answer" => answer,
      "why" => text(check["why"], @caps.why)
    }
  end

  defp check(_), do: nil

  # Blank choices are dropped and the answer follows its choice; an answer that
  # pointed at a dropped or trimmed choice ends up out of range.
  defp choices(raw, answer) when is_list(raw) do
    kept =
      raw
      |> Enum.with_index()
      |> Enum.filter(fn {choice, _} -> is_binary(choice) and String.trim(choice) != "" end)
      |> Enum.take(@caps.choices)

    choices = Enum.map(kept, fn {choice, _} -> text(choice, @caps.choice) end)
    {choices, Enum.find_index(kept, fn {_, index} -> index == answer end) || -1}
  end

  defp choices(_raw, answer), do: {[], answer}

  defp doc_url(url) do
    if DocLinks.allowed?(url), do: String.trim(url), else: ""
  end

  defp maps(list) when is_list(list), do: Enum.filter(list, &is_map/1)
  defp maps(_), do: []

  defp text(value, max) when is_binary(value), do: value |> String.trim() |> Text.clamp(max)
  defp text(_, _), do: ""
end
