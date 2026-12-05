defmodule UformWeb.PlanText do
  @moduledoc """
  Plan-specific text and small derivations for the screens: skill names,
  the reasons a skill is in the plan, the finish date and today's session.
  Pure; durations, dates and levels are formatted by `UformWeb.Format`.
  """

  alias Uform.Paths.Progress
  alias Uform.Planning.Schedule
  alias Uform.Skills.Graph

  @type reason ::
          :goal
          | {:prerequisite_of, String.t()}
          | %{String.t() => String.t()}

  @doc """
  Maps every skill key of the graph to its name.

  ## Examples

      iex> graph = Uform.Skills.Graph.new(Uform.Skills.Catalog.dev())
      iex> UformWeb.PlanText.names(graph)["elixir"]
      "Elixir"
  """
  @spec names(Graph.t()) :: %{String.t() => String.t()}
  def names(%Graph{skills: skills}), do: Map.new(skills, fn {key, skill} -> {key, skill.name} end)

  @doc """
  The name of `key`, or the key itself when it is unknown.

  ## Examples

      iex> UformWeb.PlanText.skill_name(%{"ecto" => "Ecto"}, "ecto")
      "Ecto"

      iex> UformWeb.PlanText.skill_name(%{}, "u-zig")
      "u-zig"
  """
  @spec skill_name(%{String.t() => String.t()}, String.t()) :: String.t()
  def skill_name(names, key), do: Map.get(names, key, key)

  @doc """
  Up to `limit` `{key, name}` pairs from `names` whose name contains `query`,
  ignoring case and surrounding spaces, leaving out the keys in `exclude`.
  Names that start with the query come first, then shorter names, then the
  rest alphabetically. A blank query matches nothing.

  ## Examples

      iex> names = %{"elixir" => "Elixir", "ecto" => "Ecto", "exunit" => "ExUnit", "u-nx" => "Nx for Elixir"}
      iex> UformWeb.PlanText.search_skills(names, "elix", [])
      [{"elixir", "Elixir"}, {"u-nx", "Nx for Elixir"}]
      iex> UformWeb.PlanText.search_skills(names, " E ", ["ecto"], 2)
      [{"elixir", "Elixir"}, {"exunit", "ExUnit"}]
      iex> UformWeb.PlanText.search_skills(names, "  ", [])
      []
  """
  @spec search_skills(%{String.t() => String.t()}, String.t(), [String.t()], pos_integer()) ::
          [{String.t(), String.t()}]
  def search_skills(names, query, exclude, limit \\ 8) when is_binary(query) do
    case query |> String.trim() |> String.downcase() do
      "" ->
        []

      needle ->
        exclude = MapSet.new(exclude)

        names
        |> Enum.filter(fn {key, name} ->
          key not in exclude and String.contains?(String.downcase(name), needle)
        end)
        |> Enum.sort_by(fn {_key, name} ->
          {not String.starts_with?(String.downcase(name), needle), String.length(name), name}
        end)
        |> Enum.take(limit)
    end
  end

  @doc """
  Why a skill is in the plan: `"Goal requires it"` first, then one line
  naming every skill it is a prerequisite of. Reasons are core reasons or the
  stored maps (`%{"kind" => "goal"}`).

  ## Examples

      iex> names = %{"ecto" => "Ecto", "otp" => "OTP", "phoenix" => "Phoenix"}
      iex> reasons = [{:prerequisite_of, "ecto"}, :goal, {:prerequisite_of, "phoenix"}, {:prerequisite_of, "otp"}]
      iex> UformWeb.PlanText.reasons(reasons, names)
      ["Goal requires it", "Needed for Ecto, Phoenix and OTP"]

      iex> UformWeb.PlanText.reasons([%{"kind" => "prerequisite_of", "key" => "ecto"}], %{"ecto" => "Ecto"})
      ["Needed for Ecto"]
  """
  @spec reasons([reason()], %{String.t() => String.t()}) :: [String.t()]
  def reasons(reasons, names) do
    reasons = Enum.map(reasons, &normalize/1)

    goal = if :goal in reasons, do: ["Goal requires it"], else: []

    needed =
      case for({:prerequisite_of, key} <- reasons, do: skill_name(names, key)) do
        [] -> []
        targets -> ["Needed for " <> join(targets)]
      end

    goal ++ needed
  end

  defp normalize(%{"kind" => "goal"}), do: :goal
  defp normalize(%{"kind" => "prerequisite_of", "key" => key}), do: {:prerequisite_of, key}
  defp normalize(reason), do: reason

  @doc """
  Joins names into a phrase: "A", "A and B", "A, B and C".

  ## Examples

      iex> UformWeb.PlanText.join(["Ecto"])
      "Ecto"
      iex> UformWeb.PlanText.join(["Ecto", "OTP", "Phoenix"])
      "Ecto, OTP and Phoenix"
      iex> UformWeb.PlanText.join([])
      ""
  """
  @spec join([String.t()]) :: String.t()
  def join([]), do: ""
  def join([name]), do: name
  def join(names), do: Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)

  @doc "The finish date at the selected pace, or `nil` when there is no study time."
  @spec finish_on(Progress.t()) :: Date.t() | nil
  def finish_on(%Progress{paces: paces, selected: selected}) do
    case Map.fetch!(paces, selected) do
      {:ok, %Schedule{finish_on: finish_on}} -> finish_on
      {:error, :no_study_time} -> nil
    end
  end

  @doc """
  Today's session: the minutes scheduled on `today`, else the date of the
  first session, else `:none`.

  ## Examples

      iex> schedule = %Uform.Planning.Schedule{sessions: [%{date: ~D[2026-12-07], step_key: "elixir", minutes: 20}], finish_on: ~D[2026-12-07], total_minutes: 20, daily_minutes: 20, pace: :steady}
      iex> UformWeb.PlanText.today_session(schedule, ~D[2026-12-05])
      {:next, ~D[2026-12-07]}
      iex> UformWeb.PlanText.today_session(schedule, ~D[2026-12-07])
      {:today, 20}
  """
  @spec today_session(Schedule.t(), Date.t()) ::
          {:today, pos_integer()} | {:next, Date.t()} | :none
  def today_session(%Schedule{sessions: sessions}, %Date{} = today) do
    case Enum.filter(sessions, &(&1.date == today)) do
      [] ->
        case sessions do
          [first | _] -> {:next, first.date}
          [] -> :none
        end

      todays ->
        {:today, Enum.sum_by(todays, & &1.minutes)}
    end
  end
end
