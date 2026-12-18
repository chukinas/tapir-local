import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :tapir, TapirWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "V4Q/K2cEkuZ4blUqtPFwvFGBL/QSWM+TooY/yWMhpcJd5qXCeypKyMRAIn8AdY9h",
  server: false

# Tests never touch the real files
config :tapir, Tapir.Board.Storage,
  checklist_path: Path.expand("../tmp/test/bid_checklist.json", __DIR__),
  bids_directory: Path.expand("../tmp/test/bids", __DIR__)

# In test we don't send emails
config :tapir, Tapir.Mailer, adapter: Swoosh.Adapters.Test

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
