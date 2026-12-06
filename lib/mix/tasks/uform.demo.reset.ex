defmodule Mix.Tasks.Uform.Demo.Reset do
  @shortdoc "Reset the dev demo learner to persona Alex as of today"

  @moduledoc """
  Puts the dev demo learner back to persona Alex as of today, so the demo
  video can be rehearsed and recorded from a clean start.

      mix uform.demo.reset [--email alex@example.com] [--fresh]

  The learner's profile, skill map, paths and sessions are rebuilt by
  `Uform.Demo.reset/3`. The AI answers already written for the same steps
  are kept, so a rehearsal's answers show again without new LLM calls;
  `--fresh` starts every step blank. The `llm_calls` budget is untouched.

  For the run sheet: run it, then reload the browser, since pages open on a
  running server still show the old data. Refuses to run in production.
  """

  use Mix.Task

  alias Uform.Accounts
  alias Uform.Accounts.Scope
  alias Uform.Demo

  @requirements ["app.start"]

  @impl Mix.Task
  def run(args) do
    if Mix.env() == :prod, do: Mix.raise("uform.demo.reset is for development data only")

    {opts, _rest} = OptionParser.parse!(args, strict: [email: :string, fresh: :boolean])
    email = Keyword.get(opts, :email, "alex@example.com")

    user =
      Accounts.get_user_by_email(email) ||
        Mix.raise("No user #{email}. Create the dev user first: mix run priv/repo/seeds.exs")

    today = Date.utc_today()

    case Demo.reset(Scope.for_user(user), today, keep_coach: not Keyword.get(opts, :fresh, false)) do
      {:ok, %{path: path, kept_coach: kept}} ->
        Mix.shell().info(
          "Reset #{email} as of #{today}: version #{path.version}, " <>
            "#{length(path.steps)} steps, coach answers kept for #{steps(kept)}"
        )

      {:error, reason} ->
        Mix.raise("Reset failed: #{inspect(reason)}")
    end
  end

  defp steps(1), do: "1 step"
  defp steps(n), do: "#{n} steps"
end
