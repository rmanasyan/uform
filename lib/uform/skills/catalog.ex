defmodule Uform.Skills.Catalog do
  @moduledoc """
  The skill catalog: kit skills, extensions, prerequisites, affinities and goal
  templates, compiled from `priv/catalog/dev/*` into one pure struct.

  All file IO happens at compile time. Any unknown skill key in the data files
  raises `ArgumentError` during compilation.
  """

  alias Uform.Skills.{Affinity, Builder, GoalTemplate, Prerequisite, Skill}

  @dir Path.join([__DIR__, "..", "..", "..", "priv", "catalog", "dev"]) |> Path.expand()
  @files ~w(skills.json extensions.exs complexity.exs prerequisites.exs affinities.exs goals.exs)
  for file <- @files, do: @external_resource(Path.join(@dir, file))

  @enforce_keys [:skills, :prerequisites, :affinities, :goal_templates]
  defstruct [:skills, :prerequisites, :affinities, :goal_templates]

  @type t :: %__MODULE__{
          skills: %{String.t() => Skill.t()},
          prerequisites: [Prerequisite.t()],
          affinities: [Affinity.t()],
          goal_templates: [GoalTemplate.t()]
        }

  @doc """
  Turns a skill name into its slug key.

      iex> Uform.Skills.Catalog.slug("React.js")
      "reactjs"
      iex> Uform.Skills.Catalog.slug("REST API")
      "rest-api"
      iex> Uform.Skills.Catalog.slug("C#")
      "csharp"
  """
  @spec slug(String.t()) :: String.t()
  defdelegate slug(name), to: Builder

  @doc "Looks up a goal template by key."
  @spec goal_template(t(), String.t()) :: {:ok, GoalTemplate.t()} | :error
  def goal_template(%__MODULE__{goal_templates: templates}, key) do
    case Enum.find(templates, &(&1.key == key)) do
      nil -> :error
      template -> {:ok, template}
    end
  end

  @data Builder.build(@dir)
  @skills @data.skills
  @prerequisites @data.prerequisites
  @affinities @data.affinities
  @goal_templates @data.goal_templates

  @doc "The development catalog, precomputed at compile time."
  @spec dev() :: t()
  def dev do
    %__MODULE__{
      skills: @skills,
      prerequisites: @prerequisites,
      affinities: @affinities,
      goal_templates: @goal_templates
    }
  end
end
