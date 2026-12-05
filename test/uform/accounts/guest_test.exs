defmodule Uform.Accounts.GuestTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.{Accounts, Demo, Profiles}
  alias Uform.Accounts.{Scope, User, UserToken}
  alias Uform.Paths.{LearningPath, PathStep, StudySession}
  alias Uform.Profiles.{CustomSkill, Goal, GoalSkill, Profile, ProfileSkill}

  # The ids of every row `user` owns, per schema.
  defp owned_ids(%User{id: user_id}) do
    profile_ids = from p in Profile, where: p.user_id == ^user_id, select: p.id
    goal_ids = from g in Goal, where: g.profile_id in subquery(profile_ids), select: g.id
    path_ids = from l in LearningPath, where: l.profile_id in subquery(profile_ids), select: l.id

    [
      {Profile, profile_ids},
      {ProfileSkill,
       from(s in ProfileSkill, where: s.profile_id in subquery(profile_ids), select: s.id)},
      {Goal, goal_ids},
      {GoalSkill, from(s in GoalSkill, where: s.goal_id in subquery(goal_ids), select: s.id)},
      {LearningPath, path_ids},
      {PathStep, from(s in PathStep, where: s.path_id in subquery(path_ids), select: s.id)},
      {StudySession,
       from(s in StudySession, where: s.path_id in subquery(path_ids), select: s.id)},
      {CustomSkill, from(c in CustomSkill, where: c.user_id == ^user_id, select: c.id)},
      {UserToken, from(t in UserToken, where: t.user_id == ^user_id, select: t.id)}
    ]
    |> Map.new(fn {schema, query} -> {schema, Repo.all(query)} end)
  end

  # How many of those rows still exist, per schema.
  defp still_there(owned_ids) do
    Map.new(owned_ids, fn {schema, ids} ->
      {schema, Repo.aggregate(from(r in schema, where: r.id in ^ids), :count)}
    end)
  end

  describe "create_guest/0" do
    test "makes an email-less guest expiring in 7 days" do
      assert {:ok, %User{} = guest} = Accounts.create_guest()
      assert guest.guest
      assert User.guest?(guest)
      assert is_nil(guest.email)

      seconds_left = DateTime.diff(guest.guest_expires_at, DateTime.utc_now())
      assert_in_delta seconds_left, 7 * 24 * 3600, 60
    end

    test "creates distinct guests" do
      {:ok, a} = Accounts.create_guest()
      {:ok, b} = Accounts.create_guest()
      refute a.id == b.id
    end
  end

  describe "purge_expired_guests/1" do
    test "deletes expired guests only, with everything they own" do
      {:ok, fresh} = Accounts.create_guest()
      {:ok, expired} = Accounts.create_guest()
      user = user_fixture()

      for guest <- [expired, fresh] do
        scope = Scope.for_user(guest)
        {:ok, _} = Demo.seed(scope, Date.utc_today())
        {:ok, _} = Profiles.create_custom_skill(scope, %{name: "Event Sourcing", complexity: 1.0})
        Accounts.generate_user_session_token(guest)
      end

      expired_ids = owned_ids(expired)
      fresh_ids = owned_ids(fresh)
      assert Enum.all?(expired_ids, fn {_schema, ids} -> ids != [] end), inspect(expired_ids)

      expired
      |> Ecto.Changeset.change(guest_expires_at: DateTime.add(DateTime.utc_now(:second), -60))
      |> Repo.update!()

      assert Accounts.purge_expired_guests(DateTime.utc_now()) == 1

      assert Repo.get(User, fresh.id)
      assert Repo.get(User, user.id)
      refute Repo.get(User, expired.id)

      assert Enum.all?(still_there(expired_ids), fn {_schema, count} -> count == 0 end)
      assert still_there(fresh_ids) == Map.new(fresh_ids, fn {s, ids} -> {s, length(ids)} end)
    end

    test "returns 0 when nothing is expired" do
      {:ok, _} = Accounts.create_guest()
      assert Accounts.purge_expired_guests(DateTime.utc_now()) == 0
    end
  end

  describe "registration" do
    test "guests can't be created through the registration changeset" do
      changeset =
        User.email_changeset(%User{}, %{
          email: nil,
          guest: true,
          guest_expires_at: DateTime.utc_now()
        })

      refute changeset.valid?
      assert %{email: ["can't be blank"]} = errors_on(changeset)
      refute Map.has_key?(changeset.changes, :guest)
      refute Map.has_key?(changeset.changes, :guest_expires_at)
    end

    test "the database rejects an email-less non-guest" do
      assert_raise Ecto.ConstraintError, ~r/email_required_unless_guest/, fn ->
        Repo.insert!(%User{email: nil})
      end
    end
  end
end
