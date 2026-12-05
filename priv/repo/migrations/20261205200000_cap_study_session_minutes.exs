defmodule Uform.Repo.Migrations.CapStudySessionMinutes do
  use Ecto.Migration

  def change do
    create constraint(:study_sessions, :minutes_max, check: "minutes <= 600")
  end
end
