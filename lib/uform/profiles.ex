defmodule Uform.Profiles do
  @moduledoc """
  The learner's inputs, scoped to a user: profile and skills, goal and goal
  skills, and custom skills. `planning_input/2` assembles them into the map
  `Uform.Planning.build/1` takes; `preview_pack/3` plans a skill map for
  another field on the same week before it is saved, and `adopt_pack/2`
  saves it as custom skills and the active goal.

  Every function takes a `Uform.Accounts.Scope` first and only touches that
  user's rows. Every write broadcasts `{:profile_changed, user_id}` on
  `"user:<id>:profile"`; see `subscribe/1`.

  Attribute maps for forms use string keys (`"skills"` is a list of
  `%{"skill_key", "level", "years"}`); don't mix string and atom keys.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Uform.Accounts.Scope
  alias Uform.Planning
  alias Uform.Planning.{Availability, Target}
  alias Uform.Profiles.{CustomSkill, Goal, GoalSkill, Profile}
  alias Uform.Repo
  alias Uform.Skills.{Catalog, Graph, Pack, Skill}

  @type result(t) :: {:ok, t} | {:error, Ecto.Changeset.t()}

  ## Subscriptions

  @doc "Subscribes the caller to `{:profile_changed, user_id}` messages for this user."
  @spec subscribe(Scope.t()) :: :ok | {:error, term()}
  def subscribe(%Scope{user: user}), do: Phoenix.PubSub.subscribe(Uform.PubSub, topic(user.id))

  defp topic(user_id), do: "user:#{user_id}:profile"

  defp broadcast({:ok, _} = result, %Scope{user: user}) do
    Phoenix.PubSub.broadcast(Uform.PubSub, topic(user.id), {:profile_changed, user.id})
    result
  end

  defp broadcast(other, _scope), do: other

  ## Profile

  @doc "The user's profile with `skills` and the active goal (with its `goal_skills`), or `nil`."
  @spec get_profile(Scope.t()) :: Profile.t() | nil
  def get_profile(%Scope{user: user}) do
    Profile
    |> where(user_id: ^user.id)
    |> preload(skills: ^from(s in Uform.Profiles.ProfileSkill, order_by: s.skill_key))
    |> preload(active_goal: [goal_skills: ^from(g in GoalSkill, order_by: g.skill_key)])
    |> Repo.one()
  end

  @doc "A changeset for `profile` with `attrs`, validated against the user's skill graph."
  @spec change_profile(Scope.t(), Profile.t(), map()) :: Ecto.Changeset.t()
  def change_profile(%Scope{user: user} = scope, %Profile{} = profile, attrs \\ %{}) do
    true = profile.user_id in [nil, user.id]
    Profile.changeset(profile, reuse_skill_ids(attrs, profile), graph(scope))
  end

  @doc """
  Inserts or updates the user's profile, with its `"skills"` replaced by the
  given list (`on_replace: :delete`).
  """
  @spec save_profile(Scope.t(), map()) :: result(Profile.t())
  def save_profile(%Scope{user: user} = scope, attrs) do
    profile = get_profile(scope) || %Profile{user_id: user.id}

    scope
    |> change_profile(profile, attrs)
    |> Repo.insert_or_update()
    |> broadcast(scope)
  end

  # Updates existing skill rows in place (by skill_key) instead of delete + insert,
  # which would trip the unique index.
  defp reuse_skill_ids(%{"skills" => skills} = attrs, %Profile{skills: existing})
       when is_list(skills) and is_list(existing) do
    ids = Map.new(existing, &{&1.skill_key, &1.id})

    skills =
      Enum.map(skills, fn
        %{"skill_key" => key} = skill when is_map_key(ids, key) ->
          Map.put_new(skill, "id", Map.fetch!(ids, key))

        skill ->
          skill
      end)

    %{attrs | "skills" => skills}
  end

  defp reuse_skill_ids(attrs, _profile), do: attrs

  ## Goals

  @doc "Sets the active goal from a catalog goal template."
  @spec set_goal_from_template(Scope.t(), String.t()) ::
          {:ok, Goal.t()} | {:error, :unknown_template | :no_profile}
  def set_goal_from_template(%Scope{} = scope, template_key) do
    with %Profile{} = profile <- fetch_profile(scope) || {:error, :no_profile},
         {:ok, template} <- fetch_template(template_key) do
      attrs = %{kind: template.kind, title: template.title, source: :template}
      scope |> insert_goal(profile, attrs, template.targets, true) |> broadcast(scope)
    end
  end

  defp fetch_template(key) do
    case Catalog.goal_template(Catalog.dev(), key) do
      {:ok, template} -> {:ok, template}
      :error -> {:error, :unknown_template}
    end
  end

  @doc """
  Makes a new goal the active one and stores `targets` as its goal skills,
  deactivating the previous goal. `attrs` has `kind`, `title`, `description`
  and `source`. Used by the template flow and by AI or keyword interpretation.

  The skills the learner added to the old goal (`origin: :user`, not
  excluded) carry over, keeping their level and importance, unless the new
  goal targets the same key. Exclusions don't carry over.

  Returns `{:error, :no_targets}` for an empty list. Every entry must be a
  `Uform.Planning.Target`; anything else is a caller bug and raises
  `FunctionClauseError` rather than being dropped.
  """
  @spec set_goal(Scope.t(), map(), [Target.t()]) ::
          {:ok, Goal.t()} | {:error, :no_profile | :no_targets | Ecto.Changeset.t()}
  def set_goal(%Scope{} = scope, attrs, targets) when is_list(targets) do
    case fetch_profile(scope) do
      nil -> {:error, :no_profile}
      _profile when targets == [] -> {:error, :no_targets}
      profile -> scope |> insert_goal(profile, attrs, targets, true) |> broadcast(scope)
    end
  end

  # With `carry?`, the old goal's learner-added skills join the new goal's
  # targets (`carried_targets/3`). Inside a caller's transaction it joins
  # that transaction, and `graph/1` sees what the caller wrote before it.
  defp insert_goal(scope, profile, attrs, targets, carry?) do
    graph = graph(scope)

    Multi.new()
    |> Multi.run(:carried, fn repo, _ ->
      {:ok, if(carry?, do: carried_targets(repo, profile, targets), else: [])}
    end)
    |> Multi.update_all(
      :deactivate,
      from(g in Goal, where: g.profile_id == ^profile.id and g.active),
      set: [active: false]
    )
    |> Multi.run(:goal, fn repo, %{carried: carried} ->
      goal_skills =
        Enum.map(targets ++ carried, fn %Target{} = t ->
          GoalSkill.changeset(
            %GoalSkill{},
            %{
              skill_key: t.key,
              target_level: t.level,
              origin: t.origin,
              importance: t.importance
            },
            graph
          )
        end)

      %Goal{profile_id: profile.id}
      |> Goal.changeset(attrs)
      |> Ecto.Changeset.put_assoc(:goal_skills, goal_skills)
      |> repo.insert()
    end)
    |> Repo.transact()
    |> case do
      {:ok, %{goal: goal}} -> {:ok, goal}
      {:error, _step, changeset, _changes} -> {:error, changeset}
    end
  end

  # A goal change keeps the skills the learner added: the old active goal's
  # `origin: :user` rows that aren't excluded, unless the new goal targets the
  # key itself (its own target wins). Exclusions stay behind: they belong to the
  # old goal's list, and one could hide a prerequisite the new goal needs.
  defp carried_targets(repo, profile, targets) do
    new_keys = MapSet.new(targets, & &1.key)

    from(gs in GoalSkill,
      join: g in Goal,
      on: g.id == gs.goal_id,
      where: g.profile_id == ^profile.id and g.active,
      where: gs.origin == :user and not gs.excluded,
      order_by: gs.skill_key
    )
    |> repo.all()
    |> Enum.reject(&MapSet.member?(new_keys, &1.skill_key))
    |> Enum.map(&GoalSkill.to_target/1)
  end

  @doc """
  Adds `skill_key` to the active goal at `target_level` (origin `:user`),
  or updates an existing row (even an excluded one) to it.
  """
  @spec add_goal_skill(Scope.t(), String.t(), integer()) ::
          {:ok, GoalSkill.t()} | {:error, :unknown_skill | :no_goal | Ecto.Changeset.t()}
  def add_goal_skill(%Scope{} = scope, skill_key, target_level) do
    with {:ok, goal} <- fetch_active_goal(scope),
         :ok <- check_known(scope, skill_key) do
      attrs = %{
        skill_key: skill_key,
        target_level: target_level,
        origin: :user,
        importance: :core,
        excluded: false
      }

      %GoalSkill{goal_id: goal.id}
      |> GoalSkill.changeset(attrs, graph(scope))
      |> Repo.insert(
        on_conflict: {:replace, [:target_level, :origin, :importance, :excluded, :updated_at]},
        conflict_target: [:goal_id, :skill_key],
        returning: true
      )
      |> broadcast(scope)
    end
  end

  @doc """
  Excludes `skill_key` from the plan. A goal skill is marked `excluded`; a
  derived prerequisite gets an excluded row of its own.
  """
  @spec exclude_goal_skill(Scope.t(), String.t()) ::
          {:ok, GoalSkill.t()} | {:error, :unknown_skill | :no_goal | Ecto.Changeset.t()}
  def exclude_goal_skill(%Scope{} = scope, skill_key) do
    with {:ok, goal} <- fetch_active_goal(scope),
         graph = graph(scope),
         :ok <- check_known_keys(graph, [skill_key]) do
      Repo
      |> exclusion_changeset(goal, skill_key, graph)
      |> Repo.insert_or_update()
      |> broadcast(scope)
    end
  end

  @doc """
  Excludes every key in `skill_keys` as `exclude_goal_skill/2` does, in one
  transaction: when a key is unknown or a row fails to save, nothing
  changes. Returns the rows in the order of the (deduplicated) keys and
  broadcasts once on success. No keys return `{:ok, []}` without a
  broadcast.
  """
  @spec exclude_goal_skills(Scope.t(), [String.t()]) ::
          {:ok, [GoalSkill.t()]} | {:error, :no_goal | :unknown_skill | Ecto.Changeset.t()}
  def exclude_goal_skills(%Scope{}, []), do: {:ok, []}

  def exclude_goal_skills(%Scope{} = scope, skill_keys) when is_list(skill_keys) do
    keys = Enum.uniq(skill_keys)

    with {:ok, goal} <- fetch_active_goal(scope),
         graph = graph(scope),
         :ok <- check_known_keys(graph, keys) do
      keys
      |> Enum.reduce(Multi.new(), &exclude_in(&2, goal, &1, graph))
      |> Repo.transact()
      |> case do
        {:ok, rows} -> broadcast({:ok, Enum.map(keys, &Map.fetch!(rows, {:exclude, &1}))}, scope)
        {:error, _step, changeset, _changes} -> {:error, changeset}
      end
    end
  end

  # One key of `exclude_goal_skills/2`; it runs inside the transaction, so it
  # sees the rows the earlier keys wrote.
  defp exclude_in(multi, goal, skill_key, graph) do
    Multi.run(multi, {:exclude, skill_key}, fn repo, _changes ->
      repo |> exclusion_changeset(goal, skill_key, graph) |> repo.insert_or_update()
    end)
  end

  # Marks the goal's row for `skill_key` excluded or, for a derived
  # prerequisite without one, builds the row that carries the exclusion.
  # `repo` is the one to read through (the transaction's, inside a Multi).
  defp exclusion_changeset(repo, %Goal{} = goal, skill_key, graph) do
    case repo.get_by(GoalSkill, goal_id: goal.id, skill_key: skill_key) do
      nil ->
        attrs = %{
          skill_key: skill_key,
          target_level: 1,
          origin: :user,
          importance: :recommended,
          excluded: true
        }

        GoalSkill.changeset(%GoalSkill{goal_id: goal.id}, attrs, graph)

      goal_skill ->
        Ecto.Changeset.change(goal_skill, excluded: true)
    end
  end

  @doc "Undoes `exclude_goal_skill/2`. Idempotent."
  @spec include_goal_skill(Scope.t(), String.t()) :: :ok | {:error, :no_goal}
  def include_goal_skill(%Scope{} = scope, skill_key) do
    with {:ok, goal} <- fetch_active_goal(scope) do
      case Repo.get_by(GoalSkill, goal_id: goal.id, skill_key: skill_key) do
        %GoalSkill{excluded: true, origin: :user, importance: :recommended} = row ->
          # the row only existed to carry the exclusion
          Repo.delete(row) |> broadcast(scope)

        %GoalSkill{excluded: true} = row ->
          row |> Ecto.Changeset.change(excluded: false) |> Repo.update() |> broadcast(scope)

        _ ->
          :noop
      end

      :ok
    end
  end

  defp check_known(scope, skill_key), do: check_known_keys(graph(scope), [skill_key])

  defp check_known_keys(graph, keys) do
    if Enum.all?(keys, &(is_binary(&1) and match?({:ok, _}, Graph.skill(graph, &1)))),
      do: :ok,
      else: {:error, :unknown_skill}
  end

  defp fetch_profile(%Scope{user: user}), do: Repo.get_by(Profile, user_id: user.id)

  defp fetch_active_goal(%Scope{user: user}) do
    query =
      from g in Goal,
        join: p in assoc(g, :profile),
        where: p.user_id == ^user.id and g.active

    case Repo.one(query) do
      nil -> {:error, :no_goal}
      goal -> {:ok, goal}
    end
  end

  ## Custom skills

  @doc """
  Creates a custom skill with key `"u-" <> Catalog.slug(name)`. Its category
  and prerequisite keys must exist in `graph/1`.
  """
  @spec create_custom_skill(Scope.t(), map()) :: result(CustomSkill.t())
  def create_custom_skill(%Scope{} = scope, attrs) do
    scope
    |> change_custom_skill(attrs)
    |> Repo.insert()
    |> broadcast(scope)
  end

  @doc """
  Creates a custom skill from `custom_attrs` (as `create_custom_skill/2`)
  and adds it to the active goal at `target_level` (origin `:user`,
  importance `:core`, as `add_goal_skill/3`), in one transaction: when
  either insert fails, neither row is saved. Broadcasts once on success.
  """
  @spec add_custom_goal_skill(Scope.t(), map(), integer()) ::
          {:ok, %{custom_skill: CustomSkill.t(), goal_skill: GoalSkill.t()}}
          | {:error, :no_goal | Ecto.Changeset.t()}
  def add_custom_goal_skill(%Scope{} = scope, custom_attrs, target_level) do
    with {:ok, goal} <- fetch_active_goal(scope) do
      Multi.new()
      |> Multi.insert(:custom_skill, change_custom_skill(scope, custom_attrs))
      |> Multi.insert(:goal_skill, fn %{custom_skill: skill} ->
        attrs = %{
          skill_key: skill.key,
          target_level: target_level,
          origin: :user,
          importance: :core,
          excluded: false
        }

        # inside the transaction, graph/1 already sees the new custom skill
        GoalSkill.changeset(%GoalSkill{goal_id: goal.id}, attrs, graph(scope))
      end)
      |> Repo.transact()
      |> case do
        {:ok, changes} -> broadcast({:ok, changes}, scope)
        {:error, _step, changeset, _changes} -> {:error, changeset}
      end
    end
  end

  @doc """
  A changeset for a new custom skill of this user with `attrs`, validated
  like `create_custom_skill/2` (key, category and prerequisites against
  `graph/1`), for forms. Nothing is saved.
  """
  @spec change_custom_skill(Scope.t(), map()) :: Ecto.Changeset.t()
  def change_custom_skill(%Scope{user: user} = scope, attrs \\ %{}) do
    CustomSkill.changeset(%CustomSkill{user_id: user.id}, attrs, graph(scope))
  end

  @doc "The user's custom skills, by key."
  @spec list_custom_skills(Scope.t()) :: [CustomSkill.t()]
  def list_custom_skills(%Scope{user: user}) do
    Repo.all(from c in CustomSkill, where: c.user_id == ^user.id, order_by: c.key)
  end

  @doc "The development catalog graph with the user's custom skills merged in."
  @spec graph(Scope.t()) :: Graph.t()
  def graph(%Scope{} = scope) do
    custom = list_custom_skills(scope)

    Graph.put_skills(
      Graph.new(Catalog.dev()),
      Enum.map(custom, &CustomSkill.to_skill/1),
      Enum.flat_map(custom, &CustomSkill.to_prerequisites/1),
      []
    )
  end

  ## Skill maps

  @doc """
  Makes a reviewed skill map (`Uform.Skills.Pack`) the learner's goal, in
  one transaction:

    * Each row becomes a custom skill keyed `Uform.Skills.Pack.key/1`, with
      the row's origin, `Uform.Skills.Pack.complexity/2` of its hours, and
      an edge to each row it requires at that row's level. A custom skill
      with the same key is updated in place, so adopting a map again, or
      another map that shares a skill, doesn't fail on the key.
    * A new active goal of source `:pack`, with the map's kind and title,
      targets every row (`Uform.Skills.Pack.targets/1`). Unlike a goal
      change, the old goal's learner-added skills stay behind: software
      skills don't belong in another field's map.

  The pack is checked again first (`Uform.Skills.Pack.changeset/2`): an
  invalid one is `{:error, changeset}` and writes nothing, as does a row or
  goal that fails to save. Broadcasts once on success.
  """
  @spec adopt_pack(Scope.t(), Pack.t()) ::
          {:ok, Goal.t()} | {:error, :no_profile | Ecto.Changeset.t()}
  def adopt_pack(%Scope{} = scope, %Pack{} = pack) do
    with %Profile{} = profile <- fetch_profile(scope) || {:error, :no_profile},
         {:ok, pack} <- pack |> Pack.changeset(%{}) |> Ecto.Changeset.apply_action(:adopt) do
      attrs = %{kind: pack.kind, title: pack.title, source: :pack}

      scope
      |> pack_skill_changesets(pack)
      |> Enum.with_index()
      |> Enum.reduce(Multi.new(), fn {changeset, i}, multi ->
        Multi.insert(multi, {:custom_skill, i}, changeset,
          on_conflict: {:replace, [:name, :complexity, :prerequisites, :origin, :updated_at]},
          conflict_target: [:user_id, :key]
        )
      end)
      # inside the transaction, so graph/1 already sees the map's skills
      |> Multi.run(:goal, fn _repo, _skills ->
        insert_goal(scope, profile, attrs, Pack.targets(pack), false)
      end)
      |> Repo.transact()
      |> case do
        {:ok, %{goal: goal}} -> broadcast({:ok, goal}, scope)
        {:error, _step, changeset, _changes} -> {:error, changeset}
      end
    end
  end

  # Each row as a custom skill of this user, validated against the user's
  # graph with the map's skills merged in, since the rows require each other.
  defp pack_skill_changesets(%Scope{user: user} = scope, %Pack{skills: rows}) do
    by_id = Map.new(rows, &{&1.id, &1})
    skills = Enum.map(rows, &%Skill{key: Pack.key(&1), name: &1.name})
    graph = Graph.put_skills(graph(scope), skills, [], [])

    for row <- rows do
      prerequisites =
        for id <- row.requires,
            {:ok, required} <- [Map.fetch(by_id, id)],
            do: %{key: Pack.key(required), min_level: required.level}

      attrs = %{
        name: row.name,
        complexity: Pack.complexity(row.hours, row.level),
        prerequisites: prerequisites
      }

      CustomSkill.changeset(%CustomSkill{user_id: user.id, origin: row.origin}, attrs, graph)
    end
  end

  ## Planning

  @doc """
  The exact map `Uform.Planning.build/1` takes, from the user's profile and
  active goal, planning from `today`. For a skill map's goal (`source:
  :pack`) years as a developer don't count (`experience_years: nil`), as
  `preview_pack/3` planned it.
  """
  @spec planning_input(Scope.t(), Date.t()) ::
          {:ok, Planning.input()} | {:error, :no_profile | :no_goal}
  def planning_input(%Scope{} = scope, %Date{} = today) do
    case get_profile(scope) do
      nil -> {:error, :no_profile}
      %Profile{active_goal: nil} -> {:error, :no_goal}
      profile -> {:ok, build_input(scope, profile, today)}
    end
  end

  defp build_input(scope, profile, today) do
    {excluded, included} = Enum.split_with(profile.active_goal.goal_skills, & &1.excluded)

    %{
      graph: graph(scope),
      levels: Map.new(profile.skills, &{&1.skill_key, &1.level}),
      experience_years: experience_years(profile),
      targets: Enum.map(included, &GoalSkill.to_target/1),
      excluded: MapSet.new(excluded, & &1.skill_key),
      availability: availability(profile),
      from: today
    }
  end

  defp experience_years(%Profile{active_goal: %Goal{source: :pack}}), do: nil
  defp experience_years(%Profile{experience_years: years}), do: years

  @doc """
  Plans a skill map (`Uform.Skills.Pack`) on the user's week before it is
  saved, from `today`: the pack's own graph and targets and the profile's
  availability. Neither the learner's levels nor their years as a
  developer count in a field outside software, so there are no known
  levels and experience doesn't apply (`experience_years: nil`). Nothing
  is stored.
  """
  @spec preview_pack(Scope.t(), Pack.t(), Date.t()) ::
          {:ok, Planning.Outcome.t()} | {:error, :no_profile | {:cycle, [String.t()]}}
  def preview_pack(%Scope{} = scope, %Pack{} = pack, %Date{} = today) do
    case get_profile(scope) do
      nil ->
        {:error, :no_profile}

      profile ->
        Planning.build(%{
          graph: Pack.to_graph(pack),
          levels: %{},
          experience_years: nil,
          targets: Pack.targets(pack),
          excluded: MapSet.new(),
          availability: availability(profile),
          from: today
        })
    end
  end

  defp availability(profile) do
    %Availability{
      weekly_minutes: profile.weekly_minutes,
      session_minutes: profile.session_minutes,
      study_days: profile.study_days,
      pace: profile.pace,
      deadline: profile.deadline
    }
  end
end
