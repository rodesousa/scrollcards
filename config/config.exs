# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :scrollcards,
  ecto_repos: [Scrollcards.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :scrollcards, ScrollcardsWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ScrollcardsWeb.ErrorHTML, json: ScrollcardsWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Scrollcards.PubSub,
  live_view: [signing_salt: "5zXRVl2n"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :scrollcards, Scrollcards.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  scrollcards: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  scrollcards: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

config :scrollcards, Oban,
  repo: Scrollcards.Repo,
  queues: [default: 10, llm: 2],
  plugins: [
    {Oban.Plugins.Cron,
     crontab: [
       # rafraîchit tous les flux RSS non archivés, une fois par jour (heure de Paris)
       {"0 6 * * *", Scrollcards.Workers.RefreshFlux}
     ],
     timezone: "Europe/Paris"}
  ]

config :elixir, :time_zone_database, Tzdata.TimeZoneDatabase

config :scrollcards, :generation, Scrollcards.Generation.LLM
config :scrollcards, :generation_model, "deepseek/deepseek-v4.1-flash-1214"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
