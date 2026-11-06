import Config

config :orbital_workbench,
  run_queue: false,
  artifact_directory: Path.expand("../tmp/test-runs", __DIR__)

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :orbital_workbench, OrbitalWorkbench.Repo,
  database: Path.expand("../orbital_workbench_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :orbital_workbench, OrbitalWorkbenchWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "e1xKLwzRHlOKYyalRdj1TQ3b3DY+90Sh1DSvG7C4RmSQFgoA3vEOyF+LSGZQqGou",
  server: false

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
