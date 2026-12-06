defmodule Uform.Coach.Fallback do
  @moduledoc """
  Deterministic stand-ins for the model, used when a call fails. Pure.

  `interpret_goal/3` is a keyword matcher: it finds catalog skills named in the
  text and the goal template whose title shares the most words with it.
  """

  alias Uform.Coach.{GoalInterpretation, StepSyllabus, Text, TopicCards, TransferNotes}
  alias Uform.Paths.PathStep
  alias Uform.Skills.{GoalTemplate, Graph}

  @stopwords ~w(a an and the build deploy ship developer engineer stack app service)

  @doc """
  Matches `text` against the catalog and `templates`. Returns `:no_match` when
  it names no skill and shares no word with any template title.
  """
  @spec interpret_goal(String.t(), Graph.t(), [GoalTemplate.t()]) ::
          {:ok, GoalInterpretation.t()} | :no_match
  def interpret_goal(text, %Graph{} = graph, templates) when is_binary(text) do
    lower = String.downcase(text)
    matched = matched_skills(lower, graph)

    case best_template(lower, matched, templates) do
      %GoalTemplate{} = template -> {:ok, from_template(template, matched)}
      nil when matched == [] -> :no_match
      nil -> {:ok, from_skills(text, matched)}
    end
  end

  @doc """
  Standard notes for a step when the model gave none: the affinities into the
  step's skill whose source the learner knows (strongest first, at most 3,
  leaving out a note the step already shows as its own transfer note), no
  differences, pitfalls or links (the catalog has no doc URLs), keep as the
  adjustment, and a generic 20-minute micro-task, whatever the session length.
  """
  @spec transfer_notes(PathStep.t(), Graph.t(), %{String.t() => non_neg_integer()}) ::
          TransferNotes.t()
  def transfer_notes(%PathStep{} = step, %Graph{} = graph, levels) do
    carries =
      graph.affinities
      |> Map.get(step.skill_key, [])
      |> Enum.filter(&(Map.get(levels, &1.from, 0) >= 1))
      |> Enum.reject(&(String.trim(&1.note) == String.trim(step.transfer_note || "")))
      |> Enum.sort_by(& &1.factor, :desc)
      |> Enum.take(3)
      |> Enum.map(&struct!(TransferNotes.CarriesOver, from: &1.from, note: &1.note))

    %TransferNotes{
      carries_over: carries,
      differs: [],
      pitfalls: [],
      adjust: %TransferNotes.Adjust{
        action: :keep,
        pct: 0,
        reason: "These are standard notes; the coach could not tailor them."
      },
      micro_task:
        "Spend 20 minutes on the official #{step.name} getting-started guide, " <>
          "then write down one thing that works differently from what you know.",
      doc_links: []
    }
  end

  @doc """
  The self-check for a step when the readiness questions couldn't be asked:
  three things to try without help, naming the step's skill and, where the
  step has one, the skill it transfers from.
  """
  @spec self_check(PathStep.t(), %{String.t() => String.t()}) :: [String.t()]
  def self_check(%PathStep{} = step, names) do
    source =
      case step.transfer_from do
        nil -> "what you already know"
        key -> Map.get(names, key, "what you already know")
      end

    [
      "Explain what #{step.name} is for, in your own words, without notes.",
      "Build or change something small with #{step.name} using only the official docs.",
      "Say where #{step.name} differs from #{source}."
    ]
  end

  @phases [
    {"Get set up", "Install what you need and run your first %s example.", 1},
    {"Core ideas", "Learn the main ideas of %s and how they fit together.", 3},
    {"Practise", "Practise the everyday moves in %s until they feel familiar.", 3},
    {"Build something small", "Build a small thing with %s from start to finish.", 2},
    {"Review", "Look back at what you built in %s and fill the gaps.", 1}
  ]

  @doc """
  The standard topic list for a step when the model gave none: the first
  `min(5, total)` of five phases (set up, core ideas, practise, build, review)
  weighted 1, 3, 3, 2, 1, with no carry-overs.
  """
  @spec syllabus(PathStep.t(), pos_integer()) :: StepSyllabus.t()
  def syllabus(%PathStep{} = step, total) when is_integer(total) and total > 0 do
    topics =
      @phases
      |> Enum.take(min(5, total))
      |> Enum.map(fn {title, goal, weight} ->
        struct!(StepSyllabus.Topic,
          title: title,
          goal: String.replace(goal, "%s", step.name),
          sessions: weight,
          carry: struct!(StepSyllabus.Topic.Carry, from: "none", note: "")
        )
      end)

    %StepSyllabus{topics: topics}
  end

  @doc """
  The standard session for each of `kinds` when the model gave no cards: the
  topic's goal as the idea, a task that points at a trusted guide, no link and
  no check. `topic` is anything with a `title` and a `goal`.
  """
  @spec cards(PathStep.t(), %{title: String.t(), goal: String.t()}, [:try | :practise | :use]) ::
          TopicCards.t()
  def cards(%PathStep{} = step, %{title: title, goal: goal}, kinds) when is_list(kinds) do
    %TopicCards{
      cards:
        for kind <- kinds do
          struct!(TopicCards.Card,
            kind: kind,
            idea: goal,
            task: "Spend this session on #{title}, using a trusted guide for #{step.name}.",
            doc_url: "",
            check: nil
          )
        end
    }
  end

  defp matched_skills(lower, graph) do
    graph.skills
    |> Enum.filter(fn {key, skill} -> Enum.any?(variants(key, skill), &token?(lower, &1)) end)
    |> Enum.map(fn {key, _} -> key end)
    |> Enum.sort()
  end

  defp variants(key, skill) do
    name = String.downcase(skill.name)

    [name, String.replace_suffix(name, ".js", ""), key]
    |> Enum.filter(&(String.length(&1) >= 3))
    |> Enum.uniq()
  end

  defp token?(lower, word) do
    Regex.match?(~r/(^|[^a-z0-9])#{Regex.escape(word)}($|[^a-z0-9])/, lower)
  end

  defp best_template(lower, matched, templates) do
    templates
    |> Enum.with_index()
    |> Enum.map(fn {template, index} ->
      overlap = Enum.count(template.targets, &(&1.key in matched))
      {score(lower, template), overlap, index, template}
    end)
    |> Enum.filter(fn {score, _, _, _} -> score >= 1 end)
    |> Enum.sort_by(fn {score, overlap, index, _} -> {-score, -overlap, index} end)
    |> case do
      [{_, _, _, template} | _] -> template
      [] -> nil
    end
  end

  defp score(lower, template) do
    template.title
    |> String.downcase()
    |> String.split(~r/[^a-z0-9.#+]+/, trim: true)
    |> Enum.reject(&(&1 in @stopwords))
    |> Enum.uniq()
    |> Enum.count(&token?(lower, &1))
  end

  defp from_template(template, matched) do
    own = Enum.map(template.targets, & &1.key)

    skills =
      Enum.map(template.targets, fn t ->
        skill(t.key, t.level, t.importance, "Part of #{template.title}")
      end) ++
        for key <- matched, key not in own, do: skill(key, 2, :core, "Named in your goal")

    %GoalInterpretation{
      kind: template.kind,
      title: template.title,
      unknown_terms: [],
      skills: skills
    }
  end

  defp from_skills(text, matched) do
    %GoalInterpretation{
      kind: :project,
      title: text |> String.trim() |> Text.clamp(80),
      unknown_terms: [],
      skills: Enum.map(matched, &skill(&1, 2, :core, "Named in your goal"))
    }
  end

  defp skill(key, level, importance, why) do
    struct!(GoalInterpretation.Skill,
      key: key,
      target_level: level,
      importance: importance,
      why: why
    )
  end
end
