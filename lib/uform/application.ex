defmodule Uform.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      UformWeb.Telemetry,
      Uform.Repo,
      {DNSCluster, query: Application.get_env(:uform, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Uform.PubSub},
      # Start a worker by calling: Uform.Worker.start_link(arg)
      # {Uform.Worker, arg},
      # Start to serve requests, typically the last entry
      UformWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Uform.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    UformWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
