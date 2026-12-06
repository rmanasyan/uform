defmodule Uform.Repo.Migrations.CreateLlmCalls do
  use Ecto.Migration

  def change do
    create table(:llm_calls, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :kind, :string, null: false
      add :model, :string
      add :input_tokens, :integer, null: false, default: 0
      add :output_tokens, :integer, null: false, default: 0
      add :latency_ms, :integer
      add :outcome, :string, null: false
      add :error_reason, :string

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:llm_calls, :outcome_known, check: "outcome in ('ok', 'error')")
    create index(:llm_calls, [:inserted_at])
    create index(:llm_calls, [:user_id])
  end
end
