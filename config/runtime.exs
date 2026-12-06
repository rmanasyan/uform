import Config
import Dotenvy

# Secrets come from environment variables. In dev a gitignored `.env` file
# may provide them too (a missing file is fine); real environment variables
# always win. Test and production read the environment only, so a real key
# never leaks into the test config by accident.
if config_env() == :dev do
  source!([Path.expand(".env"), System.get_env()])
else
  source!([System.get_env()])
end

config :uform, :llm,
  api_key: env!("ANTHROPIC_API_KEY", :string?, nil),
  workspace_id: env!("ANTHROPIC_WORKSPACE_ID", :string?, nil),
  model: env!("UFORM_LLM_MODEL", :string, "claude-opus-5-5"),
  daily_token_budget: env!("UFORM_LLM_DAILY_TOKENS", :integer!, 200_000),
  chaos_enabled: env!("UFORM_CHAOS", :string, "0") in ["1", "true"]

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/uform start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :uform, UformWeb.Endpoint, server: true
end

config :uform, UformWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :dev do
  # Watch only this checkout's lib and priv, so edits in other sessions'
  # worktrees under .claude/worktrees don't reload this server's tabs.
  config :phoenix_live_reload, :dirs, ["lib", "priv"]

  # Reload browser tabs when matching files change.
  config :uform, UformWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/uform_web/router\.ex$"E,
        ~r"lib/uform_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  # Proxies in front of the app: 1 for Dokploy's Traefik, 2 behind a CDN too.
  config :uform, :proxy_hops, env!("UFORM_PROXY_HOPS", :integer!, 1)

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :uform, Uform.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      raise """
      environment variable PHX_HOST is missing.
      Set it to the public host name, for example: uform.mnsn.pro
      """

  config :uform, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :uform, UformWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :uform, UformWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :uform, UformWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Mail
  #
  # Login links go out through iCloud's SMTP relay: STARTTLS on port 587,
  # verifying the server's certificate chain and host name. SMTP_PASSWORD is
  # an app-specific password for the SMTP_USERNAME account, and MAIL_FROM is an
  # address that account may send from. See docs/DEPLOY.md.
  config :uform, :mail_from, {"uform", System.fetch_env!("MAIL_FROM")}

  config :uform, Uform.Mailer,
    adapter: Swoosh.Adapters.SMTP,
    relay: "smtp.mail.me.com",
    port: 587,
    username: System.fetch_env!("SMTP_USERNAME"),
    password: System.fetch_env!("SMTP_PASSWORD"),
    ssl: false,
    tls: :always,
    auth: :always,
    tls_options: [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      server_name_indication: ~c"smtp.mail.me.com",
      depth: 99,
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]
end
