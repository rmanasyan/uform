defmodule Uform.Demo.Personas do
  @moduledoc """
  Hand-written demo learners used by `mix uform.plan` and the tests.
  """

  alias Uform.Planning.Availability

  @type persona :: %{
          name: String.t(),
          experience_years: non_neg_integer(),
          levels: %{String.t() => 0..4},
          goal_template: String.t(),
          availability: Availability.t()
        }

  @doc """
  Alex: a six-year frontend developer (React, TypeScript) moving to Elixir
  backend work with 300 minutes a week, three 20-minute sessions each
  weekday.
  """
  @spec alex() :: persona()
  def alex do
    %{
      name: "Alex",
      experience_years: 6,
      levels: %{
        "javascript" => 4,
        "typescript" => 4,
        "reactjs" => 4,
        "nextjs" => 3,
        "html" => 4,
        "css" => 4,
        "tailwind" => 3,
        "jest" => 3,
        "git" => 3,
        "nodejs" => 2,
        "rest-api" => 3,
        "graphql" => 2,
        "sql" => 1,
        "docker" => 1,
        "linux" => 1,
        "figma" => 2
      },
      goal_template: "elixir-backend-developer",
      availability: %Availability{
        weekly_minutes: 300,
        session_minutes: 20,
        study_days: [1, 2, 3, 4, 5],
        pace: :steady,
        deadline: ~D[2027-06-30]
      }
    }
  end

  @doc "Looks a persona up by name (`\"alex\"`)."
  @spec fetch(String.t()) :: {:ok, persona()} | :error
  def fetch("alex"), do: {:ok, alex()}
  def fetch(_), do: :error
end
