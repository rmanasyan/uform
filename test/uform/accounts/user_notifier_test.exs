defmodule Uform.Accounts.UserNotifierTest do
  use ExUnit.Case, async: true

  import Swoosh.TestAssertions

  alias Uform.Accounts.{User, UserNotifier}

  @url "https://uform.test/users/log-in/token"

  describe "deliver_login_instructions/2" do
    test "sends a confirmation link from the configured sender to a new user" do
      user = %User{email: "new@uform.test", confirmed_at: nil}

      assert {:ok, email} = UserNotifier.deliver_login_instructions(user, @url)

      assert email.from == {"uform", "test@uform.localhost"}
      assert email.from == Application.fetch_env!(:uform, :mail_from)
      assert_email_sent(to: [{"", "new@uform.test"}], subject: "Confirmation instructions")
    end

    test "sends a magic link from the configured sender to a confirmed user" do
      user = %User{email: "known@uform.test", confirmed_at: ~U[2026-12-06 09:00:00Z]}

      assert {:ok, email} = UserNotifier.deliver_login_instructions(user, @url)

      assert email.from == {"uform", "test@uform.localhost"}
      assert_email_sent(to: [{"", "known@uform.test"}], subject: "Log in instructions")
    end
  end

  describe "deliver_update_email_instructions/2" do
    test "sends from the configured sender" do
      user = %User{email: "known@uform.test"}

      assert {:ok, email} = UserNotifier.deliver_update_email_instructions(user, @url)

      assert email.from == {"uform", "test@uform.localhost"}
    end
  end
end
