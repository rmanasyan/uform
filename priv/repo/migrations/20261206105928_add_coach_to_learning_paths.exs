defmodule Uform.Repo.Migrations.AddCoachToLearningPaths do
  use Ecto.Migration

  def change do
    alter table(:learning_paths) do
      add :coach, :map
    end
  end
end
