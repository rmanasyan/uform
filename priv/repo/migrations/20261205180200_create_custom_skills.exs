defmodule Uform.Repo.Migrations.CreateCustomSkills do
  use Ecto.Migration

  def change do
    create table(:custom_skills, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :key, :string, null: false
      add :name, :string, null: false
      add :category_key, :string
      add :complexity, :float, null: false, default: 1.0
      add :origin, :string, null: false, default: "user"
      add :prerequisites, :jsonb, null: false, default: "[]"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:custom_skills, [:user_id, :key])
    create constraint(:custom_skills, :origin_valid, check: "origin IN ('user', 'ai')")
    create constraint(:custom_skills, :complexity_range, check: "complexity BETWEEN 0.3 AND 1.6")
  end
end
