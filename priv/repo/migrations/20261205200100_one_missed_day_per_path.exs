defmodule Uform.Repo.Migrations.OneMissedDayPerPath do
  use Ecto.Migration

  def change do
    # Paths.log_missed/2 upserts against this index, so a double click can't
    # record the same missed day twice.
    create unique_index(:study_sessions, [:path_id, :on_date],
             where: "status = 'missed'",
             name: :study_sessions_one_missed_per_day_index
           )
  end
end
