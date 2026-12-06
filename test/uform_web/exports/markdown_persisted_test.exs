defmodule UformWeb.Exports.MarkdownPersistedTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures
  import Uform.ProfilesFixtures

  alias Uform.Paths
  alias UformWeb.Exports.{Ics, Markdown}

  @today ~D[2026-12-07]

  test "a real persisted path renders with the live goal title and deadline" do
    scope = user_scope_fixture()
    path_fixture(scope, @today)
    {:ok, progress} = Paths.progress(scope, @today)
    profile = Uform.Profiles.get_profile(scope)

    md =
      Markdown.from_progress(progress, @today,
        goal_title: profile.active_goal.title,
        deadline: ~D[2027-01-31]
      )

    assert md =~ "# #{profile.active_goal.title}\n"
    assert md =~ "deadline Sun 31 Jan 2027"
    assert md =~ "- [ ] "

    assert Ics.from_progress(progress, url: "https://example.test/today") =~ "BEGIN:VEVENT"
  end
end
