defmodule Uform.Repo.Migrations.CreatePaths do
  use Ecto.Migration

  def change do
    create table(:learning_paths, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :profile_id, references(:profiles, type: :binary_id, on_delete: :delete_all),
        null: false

      add :goal_id, references(:goals, type: :binary_id, on_delete: :nilify_all)
      add :version, :integer, null: false
      add :status, :string, null: false, default: "active"
      add :total_minutes, :integer, null: false
      add :finish_on, :date
      add :budget_snapshot, :map, null: false, default: %{}
      add :diff, :map

      timestamps(type: :utc_datetime)
    end

    create unique_index(:learning_paths, [:profile_id, :version])

    create unique_index(:learning_paths, [:profile_id],
             where: "status = 'active'",
             name: :learning_paths_one_active_index
           )

    create index(:learning_paths, [:goal_id])
    create constraint(:learning_paths, :status_valid, check: "status IN ('active', 'superseded')")
    create constraint(:learning_paths, :version_positive, check: "version >= 1")
    create constraint(:learning_paths, :total_minutes_non_negative, check: "total_minutes >= 0")

    create table(:path_steps, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :path_id, references(:learning_paths, type: :binary_id, on_delete: :delete_all),
        null: false

      add :position, :integer
      add :skill_key, :string, null: false
      add :name, :string, null: false
      add :from_level, :integer, null: false
      add :to_level, :integer, null: false
      add :est_minutes, :integer, null: false
      add :base_minutes, :integer, null: false
      add :discount, :float, null: false, default: 0.0
      add :transfer_from, :string
      add :transfer_note, :string
      add :experience_factor, :float, null: false, default: 1.0
      add :importance, :string, null: false
      add :reasons, {:array, :map}, null: false, default: []
      add :requires, {:array, :string}, null: false, default: []
      add :status, :string, null: false, default: "pending"
      add :done_at, :utc_datetime
      add :coach, :map

      timestamps(type: :utc_datetime)
    end

    create index(:path_steps, [:path_id])

    create unique_index(:path_steps, [:path_id, :position],
             where: "position IS NOT NULL",
             name: :path_steps_path_id_position_index
           )

    create constraint(:path_steps, :from_level_range, check: "from_level BETWEEN 0 AND 3")
    create constraint(:path_steps, :to_level_range, check: "to_level BETWEEN 1 AND 4")

    create constraint(:path_steps, :minutes_non_negative,
             check: "est_minutes >= 0 AND base_minutes >= 0"
           )

    create constraint(:path_steps, :status_valid,
             check: "status IN ('pending', 'done', 'skipped')"
           )

    create constraint(:path_steps, :importance_valid,
             check: "importance IN ('core', 'recommended')"
           )

    create table(:study_sessions, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :path_id, references(:learning_paths, type: :binary_id, on_delete: :delete_all),
        null: false

      add :step_id, references(:path_steps, type: :binary_id, on_delete: :nilify_all)
      add :skill_key, :string
      add :to_level, :integer
      add :on_date, :date, null: false
      add :minutes, :integer, null: false, default: 0
      add :status, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:study_sessions, [:path_id, :on_date])
    create index(:study_sessions, [:step_id])

    create constraint(:study_sessions, :status_valid,
             check: "status IN ('planned', 'done', 'missed')"
           )

    create constraint(:study_sessions, :minutes_non_negative, check: "minutes >= 0")

    create constraint(:study_sessions, :done_has_minutes,
             check: "status <> 'done' OR (minutes > 0 AND skill_key IS NOT NULL)"
           )
  end
end
