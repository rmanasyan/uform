defmodule Uform.Coach.Fallback do
  @moduledoc """
  Deterministic stand-ins for the model, used when a call fails. Pure.

  `interpret_goal/3` is a keyword matcher: it finds catalog skills named in the
  text and the goal template whose title shares the most words with it.

  The step copy (`transfer_notes/3`'s micro-task, `self_check/2`) speaks of
  official docs and building things for a catalog skill; for a custom skill,
  a skill map's for a field outside software or one the learner added, it
  assumes neither.
  """

  alias Uform.Coach.{GoalInterpretation, StepSyllabus, Text, TopicCards, TransferNotes}
  alias Uform.Paths.PathStep
  alias Uform.Planning.Syllabus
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
  adjustment, and a generic 20-minute micro-task, whatever the session length:
  the official getting-started guide for a catalog skill, practice for a
  custom one.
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
      micro_task: micro_task(step),
      doc_links: []
    }
  end

  defp micro_task(step) do
    if custom?(step) do
      "Spend 20 minutes practising #{step.name}, then note one thing that surprised you."
    else
      "Spend 20 minutes on the official #{step.name} getting-started guide, " <>
        "then write down one thing that works differently from what you know."
    end
  end

  @doc """
  The self-check for a step when the readiness questions couldn't be asked:
  three things to try without help, naming the step's skill and, for a
  catalog skill, the official docs and (where the step has one) the skill
  it transfers from. A custom skill's lines suit any field.
  """
  @spec self_check(PathStep.t(), %{String.t() => String.t()}) :: [String.t()]
  def self_check(%PathStep{} = step, names) do
    if custom?(step), do: any_field_check(step), else: catalog_check(step, names)
  end

  defp any_field_check(step) do
    [
      "Explain what #{step.name} involves, in your own words, without notes.",
      "Try #{step.name} once from start to finish without looking anything up.",
      "Name one mistake beginners make with #{step.name}, and how you'd avoid it."
    ]
  end

  defp catalog_check(step, names) do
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

  # The standard phases of a software skill, each a topic a docs page could
  # be on (its title reads mid-sentence in lower case): set up, core ideas,
  # practice, a project's shape and, as the review, errors. Each has a goal
  # and the idea its cards state, a fact about the skill (%s).
  @software_phases [
    {"Getting started", "Install %s and run a first small example.",
     "Once %s is installed and a small example runs on your machine, every later session " <>
       "can start with code instead of setup."},
    {"Core ideas", "Learn the main ideas of %s and how they fit together.",
     "A few core ideas carry most of %s, and the rest of this step builds on them."},
    {"Everyday patterns", "Practise the patterns that come up every day in %s.",
     "Most day-to-day %s code repeats a handful of patterns, and knowing them by heart " <>
       "leaves your attention for the problem."},
    {"Project layout and tooling",
     "Set up a small %s project the way its community does, with its usual tools.",
     "A real %s project follows a layout and a set of tools other developers expect, " <>
       "which is what makes it easy to find your way around."},
    {"Errors and debugging", "Read the errors %s gives you and fill the gaps they show.",
     "Error messages in %s say a lot about how it works, so reading them closely is the " <>
       "quickest way to find what you haven't understood yet."}
  ]

  # The same five for a skill of a domain pack, which can be any field
  # (diving, pottery), so nothing assumes a computer: a start with a guide,
  # core ideas, practice, a project of the learner's own and a review.
  @any_field_phases [
    {"Getting started", "Find a good guide to %s and try the basics once.",
     "Once you've tried the basics of %s with a good guide, every later session can start " <>
       "with practice instead of getting set up."},
    {"Core ideas", "Learn the main ideas of %s and how they fit together.",
     "A few core ideas carry most of %s, and the rest of this step builds on them."},
    {"Everyday practice", "Practise the things you'll do most often in %s.",
     "Most of %s comes down to a handful of things done again and again, and doing them " <>
       "without thinking leaves your attention for the hard parts."},
    {"A small project of your own", "Use %s in a small project of your own, start to finish.",
     "A small project of your own shows which parts of %s you can already do alone and " <>
       "which you still look up."},
    {"Review", "Go back over what tripped you up in %s and fill the gaps.",
     "The mistakes you make in %s point at what you haven't understood yet, so going back " <>
       "over them is the quickest way to close the gaps."}
  ]

  @doc """
  The standard topic list for a step when the model gave none: the first
  `min(5, total)` of five phases, with no carry-overs. A catalog skill's are
  getting started, core ideas, everyday patterns, project layout and
  tooling, and errors and debugging; a domain pack skill's (key `"u-…"`, any
  field) are getting started, core ideas, everyday practice, a small project
  of your own, and review. Their sessions already sum to `total`, so
  `Uform.Planning.Syllabus.normalize/2` keeps them: one each up to five;
  past that set-up and review take one session each (two past ten), never
  scaled by weight, and the middle three share the rest 3:3:2, each at
  least one.
  """
  @spec syllabus(PathStep.t(), pos_integer()) :: StepSyllabus.t()
  def syllabus(%PathStep{} = step, total) when is_integer(total) and total > 0 do
    phases = step |> phases() |> Enum.take(min(5, total))

    topics =
      Enum.zip_with(phases, phase_sessions(length(phases), total), fn {title, goal, _idea},
                                                                      sessions ->
        struct!(StepSyllabus.Topic,
          title: title,
          goal: String.replace(goal, "%s", step.name),
          sessions: sessions,
          carry: struct!(StepSyllabus.Topic.Carry, from: "none", note: "")
        )
      end)

    %StepSyllabus{topics: topics}
  end

  # Fewer than five phases means fewer than five sessions: one each.
  defp phase_sessions(count, _total) when count < 5, do: List.duplicate(1, count)

  defp phase_sessions(5, total) do
    edge = if total <= 10, do: 1, else: 2

    middle =
      [3, 3, 2]
      |> Enum.map(&%{sessions: &1})
      |> Syllabus.normalize(total - 2 * edge)
      |> Enum.map(& &1.sessions)

    [edge | middle] ++ [edge]
  end

  @doc """
  The standard session for each of `kinds` when the model gave no cards, no
  link and no check. The idea is stated as a fact: a standard phase's own
  (`syllabus/2`), else the topic's goal as the coach wrote it. The task is a
  routine for the kind, with the topic in it mid-sentence. For a catalog
  skill, `:try` reads the pages on it in the official docs with a terminal
  open, `:practise` writes last session's work again from memory, `:use`
  puts it in something of the learner's own; the catalog has no docs URLs,
  so the docs are named, not linked. A domain pack skill (any field) gets
  the same three without a computer: a first exercise from a guide the
  learner trusts, last session again from memory, and something of their
  own. `topic` is anything with a `title` and a `goal`.
  """
  @spec cards(PathStep.t(), %{title: String.t(), goal: String.t()}, [:try | :practise | :use]) ::
          TopicCards.t()
  def cards(%PathStep{} = step, %{title: title, goal: goal}, kinds) when is_list(kinds) do
    topic = in_sentence(title, step.name)
    idea = phase_idea(phases(step), title, step.name) || goal
    field = field(step)

    %TopicCards{
      cards:
        for kind <- kinds do
          struct!(TopicCards.Card,
            kind: kind,
            idea: idea,
            task: routine(field, kind, topic, step.name),
            doc_url: "",
            check: nil
          )
        end
    }
  end

  # A custom skill (see `custom?/1`) can be any field; the catalog's are software.
  defp field(%PathStep{} = step), do: if(custom?(step), do: :any, else: :software)

  defp phases(step) do
    case field(step) do
      :any -> @any_field_phases
      :software -> @software_phases
    end
  end

  defp routine(:any, :try, topic, _skill) do
    "Pick a first exercise for #{topic} from a guide you trust, such as a book, a course or " <>
      "a teacher. Work through it slowly once, then do it again and change one thing."
  end

  defp routine(:any, :practise, topic, _skill) do
    "Without looking anything up, redo what you did last session for #{topic} from memory. " <>
      "Where you get stuck, check your guide, put it away and carry on, then add one thing more."
  end

  defp routine(:any, :use, _topic, _skill) do
    "Put what you can do so far to use in something of your own, however small. If you have " <>
      "to look something up twice, that's what to practise next."
  end

  defp routine(:software, :try, topic, skill) do
    "Find the pages on #{topic} in the official #{skill} docs and read them with a terminal " <>
      "open. Type the first example in yourself rather than pasting it, run it, then change " <>
      "one thing and run it again."
  end

  defp routine(:software, :practise, topic, _skill) do
    "With the docs closed, write what you did last session on #{topic} again from memory. " <>
      "Where you get stuck, look it up, close the docs and carry on, then make it do one " <>
      "thing more."
  end

  defp routine(:software, :use, topic, _skill) do
    "Use what you now know of #{topic} in something of your own: a short script, or one " <>
      "function in a project you already have. If you have to look something up twice, " <>
      "that's what to practise next."
  end

  defp phase_idea(phases, title, skill) do
    Enum.find_value(phases, fn
      {^title, _goal, idea} -> String.replace(idea, "%s", skill)
      _other -> nil
    end)
  end

  # The topic as it reads mid-sentence: its first letter lowered, unless its
  # first word is a name (a capital after its first letter, a digit or a
  # symbol, or a word of the skill's own name), as in "GenServer basics",
  # "SQL joins" or "Ecto changesets" in an Ecto step.
  defp in_sentence(title, skill) do
    first = title |> String.split(" ", parts: 2) |> hd()

    if name?(first, skill),
      do: title,
      else: String.downcase(String.first(title) || "") <> String.slice(title, 1..-1//1)
  end

  defp name?(word, skill) do
    rest = String.slice(word, 1..-1//1)

    rest != String.downcase(rest) or String.match?(word, ~r/[^\p{L}'-]/u) or
      word in String.split(skill)
  end

  # A custom skill, a skill map's or one the learner added, is keyed "u-…"
  # (`Uform.Profiles.CustomSkill`, `Uform.Skills.Pack.key/1`); no catalog
  # key is. Nothing about it says software.
  defp custom?(%PathStep{skill_key: "u-" <> _}), do: true
  defp custom?(%PathStep{}), do: false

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
