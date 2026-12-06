defmodule Uform.Coach do
  @moduledoc """
  The coach: the model-backed helpers, each with a deterministic fallback.

  Every function takes a `Uform.Accounts.Scope` first. A call never raises for
  a model failure: it returns a `Uform.Coach.Result` whose `status` says
  whether the value is the model's (`:ai`) or the fallback's (`:fallback`),
  with the `reason` the model gave nothing usable. All model calls go through
  `Uform.LLM.ask/1` with the user's id on the request.
  """

  alias Uform.Accounts.Scope

  alias Uform.Coach.{
    AlreadySaid,
    Fallback,
    GoalInterpretation,
    Readiness,
    ReadinessGrade,
    ReplanExplanation,
    Requests,
    Result,
    StepSyllabus,
    TopicCards,
    TransferNotes
  }

  alias Uform.LLM
  alias Uform.LLM.{Error, Request, Response}
  alias Uform.Paths
  alias Uform.Paths.LearningPath
  alias Uform.Paths.PathStep
  alias Uform.Planning.Syllabus
  alias Uform.Profiles
  alias Uform.Profiles.Goal
  alias Uform.Skills.Catalog
  alias Uform.Skills.Pack

  @min_goal_chars 3
  @max_goal_chars 500
  @max_answer_chars 1000
  @max_topic_chars 120
  @single_topic_sessions 3

  @doc """
  Trims the goal text and checks its length: under 3 characters is `:blank`,
  over 500 is `:too_long`. The coach and the goal form both use it, so bad
  text is refused before any call.
  """
  @spec check_goal_text(term()) :: {:ok, String.t()} | {:error, :blank | :too_long}
  def check_goal_text(text) when is_binary(text) do
    trimmed = String.trim(text)

    cond do
      String.length(trimmed) < @min_goal_chars -> {:error, :blank}
      String.length(trimmed) > @max_goal_chars -> {:error, :too_long}
      true -> {:ok, trimmed}
    end
  end

  def check_goal_text(_), do: {:error, :blank}

  @doc """
  Reads a free-text goal into catalog skills. A model answer is `:ai`; any
  failure is `:fallback` with the reason, and its `value` is the keyword match
  (`nil` when the words match nothing). Bad text makes no call.
  """
  @spec interpret_goal(Scope.t(), String.t()) ::
          {:ok, Result.t()} | {:error, :blank | :too_long}
  def interpret_goal(%Scope{} = scope, text) do
    with {:ok, text} <- check_goal_text(text) do
      graph = Profiles.graph(scope)

      case ask(scope, Requests.interpret_goal(text, graph)) do
        {:ok, %Response{value: %GoalInterpretation{} = value, model: model}} ->
          {:ok, %Result{status: :ai, value: value, model: model}}

        {:error, %Error{} = error} ->
          reason = Error.shown_reason(error)
          {:ok, keyword_result(graph, text, reason)}
      end
    end
  end

  @doc """
  The keyword result for `text`, for a caller whose task crashed
  (`{:exit, _}`): the same `:fallback` result `interpret_goal/2` gives on failure.
  """
  @spec interpret_goal_fallback(Scope.t(), String.t(), Error.reason()) :: Result.t()
  def interpret_goal_fallback(%Scope{} = scope, text, reason) when is_binary(text) do
    keyword_result(Profiles.graph(scope), String.trim(text), reason)
  end

  @doc """
  Makes the interpreted goal the active one. An `:ai` result is stored with
  source `:ai` and origin `:ai`; a fallback with source and origin `:keywords`.
  A fallback that matched nothing is `{:error, :no_match}`.
  """
  @spec adopt_goal(Scope.t(), Result.t(), String.t()) ::
          {:ok, Goal.t()} | {:error, term()}
  def adopt_goal(%Scope{}, %Result{value: nil}, _text), do: {:error, :no_match}

  def adopt_goal(
        %Scope{} = scope,
        %Result{status: status, value: %GoalInterpretation{} = gi},
        text
      )
      when status in [:ai, :fallback] do
    origin = if status == :ai, do: :ai, else: :keywords

    attrs = %{
      kind: gi.kind,
      title: gi.title,
      description: String.trim(text),
      source: origin
    }

    Profiles.set_goal(scope, attrs, GoalInterpretation.to_targets(gi, origin))
  end

  @doc """
  Writes the notes for one step of the active path. It always asks. An answer
  is stored on the step (`coach`, unless the step is gone by then) and
  returned as `:ai`. A failure returns the step's stored notes as `:cached`
  with the reason, else the standard notes as `:fallback`; fallbacks are never
  stored. Another user's step is `:not_found`.
  """
  @spec transfer_notes(Scope.t(), Ecto.UUID.t()) :: {:ok, Result.t()} | {:error, :not_found}
  def transfer_notes(%Scope{} = scope, step_id) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      graph = Profiles.graph(scope)
      levels = Paths.known_levels(scope)
      profile = Profiles.get_profile(scope)

      context = %{
        goal_title: goal_title(profile),
        session_minutes: profile.session_minutes,
        already_said: AlreadySaid.lines(active_steps(scope), step)
      }

      names = Map.new(graph.skills, fn {key, skill} -> {key, skill.name} end)

      case ask(scope, Requests.transfer_notes(step, names, levels, context)) do
        {:ok, %Response{value: %TransferNotes{} = notes, model: model}} ->
          store = %{
            "notes" => TransferNotes.to_map(notes),
            "model" => model,
            "at" => DateTime.utc_now() |> DateTime.to_iso8601()
          }

          store_notes(scope, step.id, store)
          {:ok, %Result{status: :ai, value: notes, model: model}}

        {:error, %Error{} = error} ->
          reason = Error.shown_reason(error)
          {:ok, notes_without_answer(step, graph, levels, reason)}
      end
    end
  end

  @doc """
  The stored notes of a step as a `:cached` result (no reason), or `nil` when
  it has none. Pure.
  """
  @spec cached_notes(PathStep.t()) :: Result.t() | nil
  def cached_notes(%PathStep{coach: %{"notes" => %{} = notes} = coach}) do
    %Result{status: :cached, value: TransferNotes.load(notes), model: coach["model"]}
  end

  def cached_notes(%PathStep{}), do: nil

  @doc """
  What to show when the model gave nothing for a step (also when its task
  crashed): the stored notes as `:cached`, else the standard notes as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec transfer_notes_fallback(Scope.t(), Ecto.UUID.t(), Error.reason()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def transfer_notes_fallback(%Scope{} = scope, step_id, reason) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      {:ok, notes_without_answer(step, Profiles.graph(scope), Paths.known_levels(scope), reason)}
    end
  end

  @doc """
  Writes the ordered topic list for one step of the active path. A step of 3
  sessions or fewer makes no call: its one-topic list is stored (model `nil`)
  and returned as `:cached`. Otherwise it asks; an answer is stored at
  `coach["syllabus"]` and returned as `:ai`. A failure returns the stored list
  as `:cached` with the reason, else the standard phases as `:fallback`, which
  are never stored. Another user's step is `:not_found`.
  """
  @spec step_syllabus(Scope.t(), Ecto.UUID.t()) :: {:ok, Result.t()} | {:error, :not_found}
  def step_syllabus(%Scope{} = scope, step_id) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      profile = Profiles.get_profile(scope)
      total = Syllabus.total_sessions(step.est_minutes, profile.session_minutes)

      if total <= @single_topic_sessions do
        {:ok, single_topic(scope, step)}
      else
        ask_syllabus(scope, step, profile, total)
      end
    end
  end

  defp ask_syllabus(scope, step, profile, total) do
    graph = Profiles.graph(scope)
    levels = Paths.known_levels(scope)

    context = %{
      goal_title: goal_title(profile),
      total_sessions: total,
      session_minutes: profile.session_minutes,
      already_said: AlreadySaid.lines(active_steps(scope), step)
    }

    case ask(scope, Requests.step_syllabus(step, skill_names(graph.skills), levels, context)) do
      {:ok, %Response{value: %StepSyllabus{} = syllabus, model: model}} ->
        store_syllabus(scope, step.id, StepSyllabus.to_map(syllabus), model)
        {:ok, %Result{status: :ai, value: syllabus, model: model}}

      {:error, %Error{} = error} ->
        {:ok, syllabus_without_answer(step, total, Error.shown_reason(error))}
    end
  end

  defp single_topic(scope, step) do
    syllabus = %StepSyllabus{
      topics: [
        struct!(StepSyllabus.Topic,
          title: step.name,
          goal: "Get hands-on with #{step.name}.",
          sessions: 1,
          carry: struct!(StepSyllabus.Topic.Carry, from: "none", note: "")
        )
      ]
    }

    store_syllabus(scope, step.id, StepSyllabus.to_map(syllabus), nil)
    %Result{status: :cached, value: syllabus, model: nil}
  end

  @doc """
  The stored topic list of a step as a `:cached` result (no reason), or `nil`
  when it has none. Pure.
  """
  @spec cached_syllabus(PathStep.t()) :: Result.t() | nil
  def cached_syllabus(%PathStep{coach: %{"syllabus" => %{"topics" => [_ | _]} = stored}}) do
    %Result{status: :cached, value: StepSyllabus.load(stored), model: stored["model"]}
  end

  def cached_syllabus(%PathStep{}), do: nil

  @doc """
  What to show when the model gave no topic list for a step (also when its
  task crashed): the stored list as `:cached`, else the standard phases as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec step_syllabus_fallback(Scope.t(), Ecto.UUID.t(), Error.reason()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def step_syllabus_fallback(%Scope{} = scope, step_id, reason) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      profile = Profiles.get_profile(scope)
      total = Syllabus.total_sessions(step.est_minutes, profile.session_minutes)
      {:ok, syllabus_without_answer(step, total, reason)}
    end
  end

  defp syllabus_without_answer(step, total, reason) do
    case cached_syllabus(step) do
      %Result{} = cached ->
        %Result{cached | reason: reason}

      nil ->
        %Result{status: :fallback, value: Fallback.syllabus(step, total), reason: reason}
    end
  end

  # A step replanned away mid-call can't hold the list; the answer still shows.
  defp store_syllabus(scope, step_id, topics_map, model) do
    value =
      Map.merge(topics_map, %{"model" => model, "at" => DateTime.to_iso8601(DateTime.utc_now())})

    case Paths.put_step_coach_in(scope, step_id, ["syllabus"], value) do
      {:ok, _step} -> :stored
      {:error, :not_found} -> :step_gone
    end
  end

  @doc """
  Writes one batch of session cards for a topic of a step. The topics are the
  stored syllabus fitted to the step's session count; a `topic` or `batch` past
  the end is clamped to the last one. With no stored syllabus nothing is asked:
  the standard session is returned as `:fallback` (reason `:unavailable`).
  An answer is shuffled, placed (`first` and `topic`, see
  `Uform.Coach.TopicCards`), stored at `coach["cards"][key]` and returned as
  `:ai`. A failure returns the stored batch as `:cached` with the reason, when
  it was dealt for this topic, else the standard session as `:fallback`, which
  is never stored. Every batch returned is placed as dealt now, or as it was
  stored. Another user's step is `:not_found`.
  """
  @spec topic_cards(Scope.t(), Ecto.UUID.t(), non_neg_integer(), non_neg_integer()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def topic_cards(%Scope{} = scope, step_id, topic, batch) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      profile = Profiles.get_profile(scope)
      plan = cards_plan(step, profile, topic, batch)

      if plan.stored? do
        ask_cards(scope, step, profile, plan)
      else
        {:ok, cards_without_answer(step, plan, :unavailable)}
      end
    end
  end

  defp ask_cards(scope, step, profile, plan) do
    context = %{
      titles: Enum.map(plan.topics, & &1.title),
      topic: plan.topic,
      goal: plan.current.goal,
      carry: carry_note(plan.current.carry),
      kinds: plan.kinds,
      first_card: plan.first_card,
      topic_sessions: plan.current.sessions,
      session_minutes: profile.session_minutes,
      earlier_tasks: earlier_tasks(step, plan)
    }

    case ask(scope, Requests.topic_cards(step, context)) do
      {:ok, %Response{value: %TopicCards{} = cards, model: model}} ->
        key = Syllabus.batch_key(plan.topic, plan.batch)

        dealt =
          cards
          |> TopicCards.shuffle_choices(:erlang.phash2({step.id, key}))
          |> placed(plan)

        store_cards(scope, step.id, key, TopicCards.to_map(dealt), model)
        {:ok, %Result{status: :ai, value: dealt, model: model}}

      {:error, %Error{} = error} ->
        {:ok, cards_without_answer(step, plan, Error.shown_reason(error))}
    end
  end

  @doc """
  The stored batch of cards for `topic` and `batch` as a `:cached` result (no
  reason), or `nil` when it has none. Pure.
  """
  @spec cached_cards(PathStep.t(), non_neg_integer(), non_neg_integer()) :: Result.t() | nil
  def cached_cards(%PathStep{coach: %{"cards" => %{} = cards}}, topic, batch) do
    case cards[Syllabus.batch_key(topic, batch)] do
      %{"cards" => [_ | _]} = stored ->
        %Result{status: :cached, value: TopicCards.load(stored), model: stored["model"]}

      _ ->
        nil
    end
  end

  def cached_cards(%PathStep{}, _topic, _batch), do: nil

  @doc """
  What to show when the model gave no cards for a batch (also when its task
  crashed): the stored batch as `:cached`, else the standard session as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec topic_cards_fallback(
          Scope.t(),
          Ecto.UUID.t(),
          non_neg_integer(),
          non_neg_integer(),
          Error.reason()
        ) :: {:ok, Result.t()} | {:error, :not_found}
  def topic_cards_fallback(%Scope{} = scope, step_id, topic, batch, reason) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      profile = Profiles.get_profile(scope)
      {:ok, cards_without_answer(step, cards_plan(step, profile, topic, batch), reason)}
    end
  end

  defp cards_without_answer(step, plan, reason) do
    with true <- plan.stored?,
         %Result{value: stored} = cached <- cached_cards(step, plan.topic, plan.batch),
         true <- TopicCards.for_topic?(stored, plan.current.title) do
      %Result{cached | reason: reason}
    else
      _none_or_another_topics ->
        %Result{
          status: :fallback,
          value: step |> Fallback.cards(plan.current, plan.kinds) |> placed(plan),
          reason: reason
        }
    end
  end

  # Where a batch dealt now for `plan` sits in its topic.
  defp placed(%TopicCards{} = cards, plan),
    do: %TopicCards{cards | first: plan.first_card, topic: plan.current.title}

  @doc """
  Records the learner's pick for card `card` of topic `topic` (`index` into the
  stored choices). The first pick stands: a card already answered is
  `:answered`, also when another tab's pick lands first (the write is
  conditional, `Uform.Paths.put_new_step_coach_in/4`). A pick outside the
  choices, or a card with nothing stored or no check, is `:bad_choice`.
  """
  @spec record_answer(Scope.t(), Ecto.UUID.t(), non_neg_integer(), non_neg_integer(), integer()) ::
          {:ok, PathStep.t()} | {:error, :not_found | :answered | :bad_choice}
  def record_answer(%Scope{} = scope, step_id, topic, card, index) do
    key = "#{topic}.#{card}"

    with {:ok, step} <- Paths.get_step(scope, step_id),
         :ok <- unanswered(step, key),
         :ok <- check_choice(stored_card(step, Profiles.get_profile(scope), topic, card), index) do
      case Paths.put_new_step_coach_in(scope, step_id, ["answers", key], index) do
        {:error, :exists} -> {:error, :answered}
        written_or_gone -> written_or_gone
      end
    end
  end

  defp unanswered(step, key) do
    if get_in(step.coach || %{}, ["answers", key]) == nil, do: :ok, else: {:error, :answered}
  end

  defp check_choice(%{check: %{choices: choices}}, index)
       when is_integer(index) and is_list(choices) and index >= 0 and index < length(choices),
       do: :ok

  defp check_choice(_card, _index), do: {:error, :bad_choice}

  # The stored card `card` of `topic`, as Today shows it: from the batch that
  # holds it as the topic is cut now, when that batch was dealt for it.
  defp stored_card(step, profile, topic, card) do
    with %{topics: topics, stored?: true} <- step_topics(step, profile),
         %{sessions: sessions, title: title} when card < sessions <- Enum.at(topics, topic),
         %{batch: batch, in_batch: in_batch} = Syllabus.locate([sessions], card),
         %Result{value: cards} <- cached_cards(step, topic, batch),
         {:ok, found} <- TopicCards.card_at(cards, title, card, in_batch) do
      found
    else
      _ -> nil
    end
  end

  # The step's topics fitted to its session count: the stored syllabus, else
  # the standard phases (`stored?: false`).
  defp step_topics(step, profile) do
    total = Syllabus.total_sessions(step.est_minutes, profile.session_minutes)

    {syllabus, stored?} =
      case cached_syllabus(step) do
        %Result{value: syllabus} -> {syllabus, true}
        nil -> {Fallback.syllabus(step, total), false}
      end

    %{topics: Syllabus.normalize(syllabus.topics, total), stored?: stored?}
  end

  # Where batch `batch` of topic `topic` sits, with both clamped to what exists.
  defp cards_plan(step, profile, topic, batch) do
    %{topics: topics, stored?: stored?} = step_topics(step, profile)
    topic = min(topic, length(topics) - 1)
    current = Enum.at(topics, topic)
    sizes = Syllabus.batches(current.sessions)
    batch = min(batch, length(sizes) - 1)

    %{
      topics: topics,
      stored?: stored?,
      topic: topic,
      batch: batch,
      current: current,
      kinds: Syllabus.kinds(current.sessions, batch),
      first_card: Syllabus.first_card(current.sessions, batch)
    }
  end

  defp carry_note(%{from: "none"}), do: nil
  defp carry_note(%{note: note}), do: note

  # The tasks of this topic's stored batches before `plan`'s, the latest 8.
  defp earlier_tasks(step, plan) do
    tasks =
      for b <- 0..(plan.batch - 1)//1,
          %Result{value: %TopicCards{} = cards} <- [cached_cards(step, plan.topic, b)],
          TopicCards.for_topic?(cards, plan.current.title),
          card <- cards.cards,
          do: card.task

    Enum.take(tasks, -8)
  end

  # A step replanned away mid-call can't hold the cards; the answer still shows.
  defp store_cards(scope, step_id, key, cards_map, model) do
    value =
      Map.merge(cards_map, %{"model" => model, "at" => DateTime.to_iso8601(DateTime.utc_now())})

    case Paths.put_step_coach_in(scope, step_id, ["cards", key], value) do
      {:ok, _step} -> :stored
      {:error, :not_found} -> :step_gone
    end
  end

  defp active_steps(scope) do
    case Paths.active_path(scope) do
      %LearningPath{steps: steps} -> steps
      nil -> []
    end
  end

  @doc """
  Explains in plain words what a version of the path changed. It always asks.
  An answer is stored on the version (`coach`) and returned as `:ai`. A failure
  returns the stored explanation as `:cached` with the reason, else `fallback`
  (the caller's sentences, built from the diff) as `:fallback`; fallbacks are
  never stored. `figures` are the study time and finish change as the app
  words them, for the prompt (see `UformWeb.PlanText.replan_figures/1`). A
  version with no diff, or another user's, is `:not_found`.
  """
  @spec explain_replan(Scope.t(), Ecto.UUID.t(), [String.t()], map()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def explain_replan(%Scope{} = scope, path_id, fallback, figures \\ %{})
      when is_list(fallback) do
    case Paths.get_version(scope, path_id) do
      {:ok, %LearningPath{diff: %{} = diff} = path} ->
        explain(scope, path, diff, fallback, figures)

      {:ok, %LearningPath{}} ->
        {:error, :not_found}

      {:error, :not_found} ->
        {:error, :not_found}
    end
  end

  defp explain(scope, path, diff, fallback, figures) do
    names = scope |> Profiles.graph() |> Map.fetch!(:skills) |> skill_names()

    context = %{
      goal_title: goal_title(Profiles.get_profile(scope)),
      version: path.version,
      figures: figures
    }

    case ask(scope, Requests.explain_replan(diff, names, context)) do
      {:ok, %Response{value: %ReplanExplanation{sentences: sentences}, model: model}} ->
        store = %{
          "explanation" => sentences,
          "model" => model,
          "at" => DateTime.utc_now() |> DateTime.to_iso8601()
        }

        store_explanation(scope, path.id, store)
        {:ok, %Result{status: :ai, value: sentences, model: model}}

      {:error, %Error{} = error} ->
        {:ok, explanation_without_answer(path, fallback, Error.shown_reason(error))}
    end
  end

  @doc """
  The stored explanation of a version as a `:cached` result (no reason), or
  `nil` when it has none. Pure.
  """
  @spec cached_explanation(LearningPath.t()) :: Result.t() | nil
  def cached_explanation(%LearningPath{coach: %{"explanation" => [_ | _] = sentences} = coach}),
    do: %Result{status: :cached, value: sentences, model: coach["model"]}

  def cached_explanation(%LearningPath{}), do: nil

  @doc """
  What to show when the model gave nothing for a version (also when its task
  crashed): the stored explanation as `:cached`, else `fallback` as
  `:fallback`, both with `reason`. Makes no call.
  """
  @spec explain_replan_fallback(LearningPath.t(), [String.t()], Error.reason()) :: Result.t()
  def explain_replan_fallback(%LearningPath{} = path, fallback, reason),
    do: explanation_without_answer(path, fallback, reason)

  @doc "The most characters one readiness answer may have."
  @spec max_answer_chars() :: pos_integer()
  def max_answer_chars, do: @max_answer_chars

  @doc """
  Asks three readiness questions about a step of the active path. An answer is
  `:ai` with a `Readiness`. A failure is `:fallback` with the reason and the
  step's self-check lines (see `Uform.Coach.Fallback.self_check/2`) as value.
  Nothing is stored. Another user's step is `:not_found`.
  """
  @spec readiness_questions(Scope.t(), Ecto.UUID.t()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def readiness_questions(%Scope{} = scope, step_id) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      graph = Profiles.graph(scope)
      names = skill_names(graph.skills)

      case ask(scope, Requests.readiness_questions(step, names, Paths.known_levels(scope))) do
        {:ok, %Response{value: %Readiness{} = value, model: model}} ->
          {:ok, %Result{status: :ai, value: value, model: model}}

        {:error, %Error{} = error} ->
          {:ok, self_check_result(step, names, Error.shown_reason(error))}
      end
    end
  end

  @doc """
  The self-check result for a step whose readiness task crashed: the same
  `:fallback` `readiness_questions/2` gives on failure. Makes no call.
  """
  @spec readiness_questions_fallback(Scope.t(), Ecto.UUID.t(), Error.reason()) ::
          {:ok, Result.t()} | {:error, :not_found}
  def readiness_questions_fallback(%Scope{} = scope, step_id, reason) do
    with {:ok, step} <- Paths.get_step(scope, step_id) do
      names = scope |> Profiles.graph() |> Map.fetch!(:skills) |> skill_names()
      {:ok, self_check_result(step, names, reason)}
    end
  end

  defp self_check_result(step, names, reason),
    do: %Result{status: :fallback, value: Fallback.self_check(step, names), reason: reason}

  @doc """
  Checks the learner's answers before a grading call: three strings, each
  trimmed and at most 1000 characters, at least one not blank. Returns the
  trimmed answers.
  """
  @spec check_answers(term()) :: {:ok, [String.t()]} | {:error, :bad_answers}
  def check_answers(answers) when is_list(answers) do
    with true <- length(answers) == Readiness.count(),
         true <- Enum.all?(answers, &is_binary/1),
         trimmed = Enum.map(answers, &String.trim/1),
         true <- Enum.all?(trimmed, &(String.length(&1) <= @max_answer_chars)),
         true <- Enum.any?(trimmed, &(&1 != "")) do
      {:ok, trimmed}
    else
      false -> {:error, :bad_answers}
    end
  end

  def check_answers(_other), do: {:error, :bad_answers}

  @doc """
  Grades the learner's answers to a readiness check. Bad answers
  (`check_answers/1`) are `:bad_answers` with no call. A grade is `:ai` with a
  `ReadinessGrade`; a failure is `:fallback` with the reason and no value, for
  the caller to show each answer beside what to look for. Nothing is stored.
  """
  @spec grade_readiness(Scope.t(), Ecto.UUID.t(), Readiness.t(), term()) ::
          {:ok, Result.t()} | {:error, :not_found | :bad_answers}
  def grade_readiness(%Scope{} = scope, step_id, %Readiness{} = readiness, answers) do
    with {:ok, step} <- Paths.get_step(scope, step_id),
         {:ok, answers} <- check_answers(answers) do
      case ask(scope, Requests.readiness_grade(step, readiness, answers)) do
        {:ok, %Response{value: %ReadinessGrade{} = value, model: model}} ->
          {:ok, %Result{status: :ai, value: value, model: model}}

        {:error, %Error{} = error} ->
          {:ok, grade_fallback(Error.shown_reason(error))}
      end
    end
  end

  @doc "The result for a grading task that crashed: a `:fallback` with no value."
  @spec grade_fallback(Error.reason()) :: Result.t()
  def grade_fallback(reason), do: %Result{status: :fallback, value: nil, reason: reason}

  @doc """
  Trims the name of a field to draft a skill map for and checks it: blank, or
  not a string, is `:blank`; over 120 characters is `:too_long`.
  `draft_domain_pack/2` checks with it, and so can a form, so bad text makes
  no call.
  """
  @spec check_topic(term()) :: {:ok, String.t()} | {:error, :blank | :too_long}
  def check_topic(text) when is_binary(text) do
    trimmed = String.trim(text)

    cond do
      trimmed == "" -> {:error, :blank}
      String.length(trimmed) > @max_topic_chars -> {:error, :too_long}
      true -> {:ok, trimmed}
    end
  end

  def check_topic(_other), do: {:error, :blank}

  @doc """
  Drafts a skill map for `topic`, a field outside the catalog. Bad text
  (`check_topic/1`) is `{:error, :blank | :too_long}`, with no call. An answer
  that clamps into a valid pack (`Uform.Coach.DomainDraft.parse/2`) is `:ai`
  with the `Uform.Skills.Pack`. Any failure, a prerequisite loop in the answer
  included, is `draft_fallback/2`'s blank pack with the reason. Nothing is
  stored. A model failure never raises.
  """
  @spec draft_domain_pack(Scope.t(), term()) :: Result.t() | {:error, :blank | :too_long}
  def draft_domain_pack(%Scope{} = scope, topic) do
    with {:ok, topic} <- check_topic(topic) do
      case ask(scope, Requests.draft_domain_pack(topic)) do
        {:ok, %Response{value: %Pack{} = pack, model: model}} ->
          %Result{status: :ai, value: pack, model: model}

        {:error, %Error{} = error} ->
          draft_fallback(topic, Error.shown_reason(error))
      end
    end
  end

  @doc """
  The result when the model gave no skill map for `topic` (also when the
  draft's task crashed): `:fallback` with `reason` and
  `Uform.Skills.Pack.blank/1` of the trimmed topic, one empty row to build the
  map by hand. Makes no call.
  """
  @spec draft_fallback(String.t(), Error.reason()) :: Result.t()
  def draft_fallback(topic, reason) when is_binary(topic),
    do: %Result{status: :fallback, value: Pack.blank(String.trim(topic)), reason: reason}

  defp explanation_without_answer(path, fallback, reason) do
    case cached_explanation(path) do
      %Result{} = cached -> %Result{cached | reason: reason}
      nil -> %Result{status: :fallback, value: fallback, reason: reason}
    end
  end

  defp skill_names(skills), do: Map.new(skills, fn {key, skill} -> {key, skill.name} end)

  defp goal_title(%{active_goal: %{title: title}}), do: title
  defp goal_title(_profile), do: "your goal"

  # A step replanned away mid-call can't hold the notes; the paid answer is
  # still returned by the caller, just not stored.
  defp store_notes(scope, step_id, store) do
    case Paths.put_step_coach(scope, step_id, store) do
      {:ok, _step} -> :stored
      {:error, :not_found} -> :step_gone
    end
  end

  # A version that vanished mid-call can't hold the explanation; the answer
  # still shows.
  defp store_explanation(scope, path_id, store) do
    case Paths.put_path_coach(scope, path_id, store) do
      {:ok, _path} -> :stored
      {:error, :not_found} -> :path_gone
    end
  end

  defp notes_without_answer(step, graph, levels, reason) do
    case cached_notes(step) do
      %Result{} = cached ->
        %Result{cached | reason: reason}

      nil ->
        value = Fallback.transfer_notes(step, graph, levels)
        %Result{status: :fallback, value: value, reason: reason}
    end
  end

  defp keyword_result(graph, text, reason) do
    value =
      case Fallback.interpret_goal(text, graph, Catalog.dev().goal_templates) do
        {:ok, interpretation} -> interpretation
        :no_match -> nil
      end

    %Result{status: :fallback, value: value, reason: reason}
  end

  # The one place a coach call reaches the model: it stamps the user on the request.
  @spec ask(Scope.t(), Request.t()) :: {:ok, Response.t()} | {:error, Error.t()}
  defp ask(%Scope{user: user}, %Request{} = request) do
    LLM.ask(%Request{request | user_id: user.id})
  end
end
