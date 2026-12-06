defmodule Uform.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias Uform.Accounts.GuestReaper
  alias Uform.LLM.Circuit

  @impl true
  def start(_type, _args) do
    Circuit.install(:uform_llm)

    children =
      [
        UformWeb.Telemetry,
        Uform.Repo,
        {DNSCluster, query: Application.get_env(:uform, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Uform.PubSub},
        {Task.Supervisor, name: Uform.TaskSupervisor},
        Uform.LLM.Chaos,
        {Uform.RateLimit, clean_period: :timer.minutes(1), key_older_than: :timer.hours(2)},
        # Start to serve requests, typically the last entry
        UformWeb.Endpoint
      ]
      |> add_guest_reaper()

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Uform.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp add_guest_reaper(children) do
    if GuestReaper.enabled?() do
      List.insert_at(children, -2, GuestReaper)
    else
      children
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    UformWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
