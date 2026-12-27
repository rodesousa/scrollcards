defmodule Scrollcards.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ScrollcardsWeb.Telemetry,
      Scrollcards.Repo,
      {Oban, Application.fetch_env!(:scrollcards, Oban)},
      {DNSCluster, query: Application.get_env(:scrollcards, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Scrollcards.PubSub},
      ScrollcardsWeb.LoginRateLimit,
      # Start a worker by calling: Scrollcards.Worker.start_link(arg)
      # {Scrollcards.Worker, arg},
      # Start to serve requests, typically the last entry
      ScrollcardsWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Scrollcards.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ScrollcardsWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
