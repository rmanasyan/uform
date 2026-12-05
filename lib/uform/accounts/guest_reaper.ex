defmodule Uform.Accounts.GuestReaper do
  @moduledoc """
  Periodically deletes expired guest users.

  Enabled by `config :uform, Uform.Accounts.GuestReaper, enabled: true`. The
  first run happens shortly after boot, then every `:interval` milliseconds
  (24 hours by default).
  """
  use GenServer

  require Logger

  alias Uform.Accounts

  @first_run_ms 30_000
  @default_interval :timer.hours(24)

  @doc "Starts the reaper."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Whether the reaper is enabled in the application config."
  @spec enabled?() :: boolean()
  def enabled? do
    :uform |> Application.get_env(__MODULE__, []) |> Keyword.get(:enabled, false)
  end

  @impl GenServer
  def init(opts) do
    config = Application.get_env(:uform, __MODULE__, [])
    interval = Keyword.get(opts, :interval) || Keyword.get(config, :interval, @default_interval)
    first_run = Keyword.get(opts, :first_run_ms, @first_run_ms)
    Process.send_after(self(), :reap, first_run)
    {:ok, %{interval: interval}}
  end

  @impl GenServer
  def handle_info(:reap, %{interval: interval} = state) do
    case Accounts.purge_expired_guests(DateTime.utc_now()) do
      0 -> :ok
      count -> Logger.info("GuestReaper deleted #{count} expired guest(s)")
    end

    Process.send_after(self(), :reap, interval)
    {:noreply, state}
  end
end
