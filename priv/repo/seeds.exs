# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     Uform.Repo.insert!(%Uform.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.

# Dev user alex@example.com, confirmed and seeded with the demo persona.
# Idempotent: an existing user is kept and a user that already has an active
# path is left untouched.
alias Uform.{Accounts, Demo, Paths, Repo}
alias Uform.Accounts.Scope

alex =
  case Accounts.get_user_by_email("alex@example.com") do
    nil ->
      {:ok, user} = Accounts.register_user(%{email: "alex@example.com"})
      user

    user ->
      user
  end

alex =
  if alex.confirmed_at do
    alex
  else
    alex |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

scope = Scope.for_user(alex)

if Paths.active_path(scope) do
  IO.puts("alex@example.com already seeded")
else
  {:ok, path} = Demo.seed(scope, Date.utc_today())

  IO.puts(
    "seeded alex@example.com (#{length(Paths.active_path(scope).steps)} steps, path #{path.id})"
  )
end
