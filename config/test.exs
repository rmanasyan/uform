import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :pbkdf2_elixir, :rounds, 1

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :uform, Uform.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  # The project database server runs on 5434 (separate from other local Postgres servers); override with PGPORT.
  port: String.to_integer(System.get_env("PGPORT", "5434")),
  database: "uform_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :uform, UformWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "nudlEWIibSnpqrGtfW3d5T7aPeoZcen9P8ykI5fpJVTYSTTxJxOc2K78AYUVNP9M",
  server: false

# In test we don't send emails
config :uform, Uform.Mailer, adapter: Swoosh.Adapters.Test
config :uform, :mail_from, {"uform", "test@uform.localhost"}

config :uform, Uform.Accounts.GuestReaper, enabled: false

# LLM calls in tests go through Req.Test stubs, with no retry delay.
config :uform, :llm,
  adapter: Uform.LLM.Mock,
  timeout_ms: 500,
  circuit: false,
  retry_delay_ms: 0,
  req_options: [plug: {Req.Test, Uform.LLM.Anthropic}, retry_log_level: false]

# Tests don't hit the limits, except the ones that narrow them on purpose.
config :uform, :rate_limits, demo: {1_000, :timer.hours(1)}, llm: nil

# Ask again that fails at once isn't held busy, except where a test sets it.
config :uform, :ask_again_hold_ms, 0

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
