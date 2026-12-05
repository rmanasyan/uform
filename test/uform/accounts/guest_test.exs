defmodule Uform.Accounts.GuestTest do
  use Uform.DataCase, async: true

  import Uform.AccountsFixtures

  alias Uform.Accounts
  alias Uform.Accounts.User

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
    test "deletes expired guests only" do
      {:ok, fresh} = Accounts.create_guest()
      {:ok, expired} = Accounts.create_guest()
      user = user_fixture()

      expired
      |> Ecto.Changeset.change(guest_expires_at: DateTime.add(DateTime.utc_now(:second), -60))
      |> Repo.update!()

      assert Accounts.purge_expired_guests(DateTime.utc_now()) == 1

      assert Repo.get(User, fresh.id)
      assert Repo.get(User, user.id)
      refute Repo.get(User, expired.id)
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
