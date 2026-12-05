defmodule Uform.Repo.Migrations.CreateGoals do
  use Ecto.Migration

  def change do
    create table(:goals, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :profile_id, references(:profiles, type: :binary_id, on_delete: :delete_all),
        null: false

      add :kind, :string, null: false
      add :title, :string, null: false
      add :description, :text
      add :source, :string, null: false
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create index(:goals, [:profile_id])
    create unique_index(:goals, [:profile_id], where: "active", name: :goals_one_active_index)
    create constraint(:goals, :kind_valid, check: "kind IN ('role', 'project', 'stack')")
    create constraint(:goals, :source_valid, check: "source IN ('template', 'ai', 'keywords')")

    create table(:goal_skills, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :goal_id, references(:goals, type: :binary_id, on_delete: :delete_all), null: false
      add :skill_key, :string, null: false
      add :target_level, :integer, null: false
      add :origin, :string, null: false
      add :importance, :string, null: false, default: "core"
      add :excluded, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:goal_skills, [:goal_id, :skill_key])
    create constraint(:goal_skills, :target_level_range, check: "target_level BETWEEN 1 AND 4")

    create constraint(:goal_skills, :origin_valid,
             check: "origin IN ('template', 'ai', 'keywords', 'user')"
           )

    create constraint(:goal_skills, :importance_valid,
             check: "importance IN ('core', 'recommended')"
           )
  end
end
