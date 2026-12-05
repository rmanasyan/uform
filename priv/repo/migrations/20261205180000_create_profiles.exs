defmodule Uform.Repo.Migrations.CreateProfiles do
  use Ecto.Migration

  def change do
    create table(:profiles, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :display_name, :string
      add :experience_years, :float, null: false, default: 0.0
      add :weekly_minutes, :integer, null: false
      add :session_minutes, :integer, null: false, default: 20
      add :study_days, {:array, :integer}, null: false
      add :pace, :string, null: false, default: "steady"
      add :deadline, :date
      add :timezone, :string, null: false, default: "Etc/UTC"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:profiles, [:user_id])
    create constraint(:profiles, :experience_years_non_negative, check: "experience_years >= 0")
    create constraint(:profiles, :weekly_minutes_positive, check: "weekly_minutes > 0")

    create constraint(:profiles, :session_minutes_range,
             check: "session_minutes BETWEEN 5 AND 120"
           )

    create constraint(:profiles, :study_days_valid,
             check: "cardinality(study_days) > 0 AND study_days <@ ARRAY[1,2,3,4,5,6,7]"
           )

    create constraint(:profiles, :pace_valid, check: "pace IN ('sprint', 'steady', 'gentle')")

    create table(:profile_skills, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :profile_id, references(:profiles, type: :binary_id, on_delete: :delete_all),
        null: false

      add :skill_key, :string, null: false
      add :level, :integer, null: false
      add :years, :float

      timestamps(type: :utc_datetime)
    end

    create unique_index(:profile_skills, [:profile_id, :skill_key])
    create constraint(:profile_skills, :level_range, check: "level BETWEEN 0 AND 4")
    create constraint(:profile_skills, :years_non_negative, check: "years IS NULL OR years >= 0")
  end
end
