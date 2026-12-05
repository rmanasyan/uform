defmodule Uform.Demo.PersonasTest do
  use ExUnit.Case, async: true

  alias Uform.Demo.Personas

  test "alex matches the brief" do
    alex = Personas.alex()
    assert alex.name == "Alex"
    assert alex.experience_years == 6
    assert alex.goal_template == "elixir-backend-developer"
    assert map_size(alex.levels) == 16
    assert alex.levels["reactjs"] == 4
    assert alex.levels["sql"] == 1
    assert alex.availability.weekly_minutes == 300
    assert alex.availability.session_minutes == 20
    assert alex.availability.study_days == [1, 2, 3, 4, 5]
    assert alex.availability.pace == :steady
    assert alex.availability.deadline == ~D[2027-06-30]
  end
end
