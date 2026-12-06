defmodule Uform.Repo.Migrations.AllowPackGoals do
  use Ecto.Migration

  # A reviewed skill map becomes a goal of its own source (D14).
  def up do
    drop constraint(:goals, :source_valid)

    create constraint(:goals, :source_valid,
             check: "source IN ('template', 'ai', 'keywords', 'pack')"
           )
  end

  # Fails while any goal still has source 'pack'.
  def down do
    drop constraint(:goals, :source_valid)
    create constraint(:goals, :source_valid, check: "source IN ('template', 'ai', 'keywords')")
  end
end
