defmodule UformWeb.GapsPathAgreementTest do
  use UformWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Uform.{Demo, Paths, Profiles}
  alias UformWeb.{Format, PlanText}

  setup :register_and_log_in_user

  # The demo marks its SQL step done, and Ecto takes its transfer from SQL:
  # Gaps plans afresh from the raised levels, Path reads the stored steps,
  # and both must show the same hours and saving for every step left.
  test "Gaps and Path show the same estimate and saving for every demo step left", %{
    conn: conn,
    scope: scope
  } do
    {:ok, _path} = Demo.seed(scope, Date.utc_today())
    names = scope |> Profiles.graph() |> PlanText.names()

    {:ok, gaps, _html} = live(conn, ~p"/gaps")
    {:ok, path, _html} = live(conn, ~p"/path")

    pending = for s <- Paths.active_path(scope).steps, s.status == :pending, do: s
    assert Enum.any?(pending, &(&1.skill_key == "ecto" and &1.transfer_from == "sql"))

    for step <- pending do
      hours = ~r/\A#{Regex.escape(Format.duration(step.est_minutes))}\z/
      assert has_element?(gaps, "#gap-#{step.skill_key} .sr-only", hours), step.skill_key
      assert has_element?(path, "#step-#{step.id} .sr-only", hours), step.skill_key

      if step.discount > 0 do
        saving =
          "#{Format.discount(step.discount)} from #{PlanText.skill_name(names, step.transfer_from)}"

        assert has_element?(gaps, "#gap-#{step.skill_key}", saving), step.skill_key
        assert has_element?(path, "#step-#{step.id}", saving), step.skill_key
      else
        refute has_element?(gaps, "#gap-#{step.skill_key}", " from "), step.skill_key
        refute has_element?(path, "#step-#{step.id}", " from "), step.skill_key
      end
    end

    # what the planner skips is covered on Gaps and skipped on Path, alike
    for step <- Paths.active_path(scope).steps, step.status == :skipped, is_nil(step.position) do
      assert has_element?(gaps, "#covered #known-#{step.skill_key}"), step.skill_key
      assert has_element?(path, "#skipped #skipped-#{step.id}"), step.skill_key
    end
  end
end
