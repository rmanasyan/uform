defmodule Uform.RuntimeConfigTest do
  # Reads config/runtime.exs as a production release would. It sets OS
  # environment variables, which are global, so it can't run async.
  use ExUnit.Case, async: false

  @prod_env %{
    "DATABASE_URL" => "ecto://postgres@localhost:5434/uform_prod_config",
    "SECRET_KEY_BASE" => String.duplicate("s", 64),
    "PHX_HOST" => "uform.example.test",
    "SMTP_USERNAME" => "smtp-user@uform.test",
    "SMTP_PASSWORD" => "not-a-real-password",
    "MAIL_FROM" => "hello@uform.test"
  }

  setup do
    saved = Map.new(Map.keys(@prod_env), &{&1, System.get_env(&1)})

    on_exit(fn ->
      Enum.each(saved, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end)
  end

  defp read_prod_config(env) do
    Enum.each(Map.keys(@prod_env), &System.delete_env/1)
    System.put_env(env)
    Config.Reader.read!("config/runtime.exs", env: :prod, target: :host)
  end

  test "sends mail through iCloud SMTP with STARTTLS and peer verification" do
    config = read_prod_config(@prod_env)[:uform]

    assert config[:mail_from] == {"uform", "hello@uform.test"}
    assert config[UformWeb.Endpoint][:url][:host] == "uform.example.test"

    mailer = config[Uform.Mailer]
    assert mailer[:adapter] == Swoosh.Adapters.SMTP
    assert mailer[:relay] == "smtp.mail.me.com"
    assert mailer[:port] == 587
    assert mailer[:username] == "smtp-user@uform.test"
    assert mailer[:password] == "not-a-real-password"
    assert {mailer[:ssl], mailer[:tls], mailer[:auth]} == {false, :always, :always}

    tls = mailer[:tls_options]
    assert tls[:verify] == :verify_peer
    assert tls[:server_name_indication] == ~c"smtp.mail.me.com"
    assert [_ | _] = tls[:cacerts]
    assert is_function(tls[:customize_hostname_check][:match_fun])
  end

  test "refuses to boot without PHX_HOST" do
    assert_raise RuntimeError, ~r/PHX_HOST is missing/, fn ->
      read_prod_config(Map.delete(@prod_env, "PHX_HOST"))
    end
  end

  for name <- ~w(SMTP_USERNAME SMTP_PASSWORD MAIL_FROM) do
    test "refuses to boot without #{name}" do
      assert_raise System.EnvError, ~r/#{unquote(name)}/, fn ->
        read_prod_config(Map.delete(@prod_env, unquote(name)))
      end
    end
  end
end
