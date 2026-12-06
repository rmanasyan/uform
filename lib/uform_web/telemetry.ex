defmodule UformWeb.Telemetry do
  use Supervisor
  import Telemetry.Metrics

  def start_link(arg) do
    Supervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @impl true
  def init(_arg) do
    children = [
      # Telemetry poller will execute the given period measurements
      # every 10_000ms. Learn more here: https://telemetry-metrics.hexdocs.pm
      {:telemetry_poller, measurements: periodic_measurements(), period: 10_000}
      # Add reporters as children of your supervision tree.
      # {Telemetry.Metrics.ConsoleReporter, metrics: metrics()}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  def metrics do
    [
      # Phoenix Metrics
      summary("phoenix.endpoint.start.system_time",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.endpoint.stop.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.start.system_time",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.exception.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.stop.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.socket_connected.duration",
        unit: {:native, :millisecond}
      ),
      sum("phoenix.socket_drain.count"),
      summary("phoenix.channel_joined.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.channel_handled_in.duration",
        tags: [:event],
        unit: {:native, :millisecond}
      ),

      # Database Metrics
      summary("uform.repo.query.total_time",
        unit: {:native, :millisecond},
        description: "The sum of the other measurements"
      ),
      summary("uform.repo.query.decode_time",
        unit: {:native, :millisecond},
        description: "The time spent decoding the data received from the database"
      ),
      summary("uform.repo.query.query_time",
        unit: {:native, :millisecond},
        description: "The time spent executing the query"
      ),
      summary("uform.repo.query.queue_time",
        unit: {:native, :millisecond},
        description: "The time spent waiting for a database connection"
      ),
      summary("uform.repo.query.idle_time",
        unit: {:native, :millisecond},
        description:
          "The time the connection spent waiting before being checked out for the query"
      ),

      # LLM Metrics (the facade's `[:uform, :llm, :call]` span), without the
      # faults the chaos panel injects
      counter("llm.call.count",
        event_name: [:uform, :llm, :call, :stop],
        keep: &real_call?/1,
        tags: [:kind, :outcome],
        tag_values: &llm_tags/1
      ),
      summary("llm.call.duration",
        event_name: [:uform, :llm, :call, :stop],
        measurement: :duration,
        unit: {:native, :millisecond},
        keep: &real_call?/1,
        tags: [:kind]
      ),
      sum("llm.call.input_tokens",
        event_name: [:uform, :llm, :call, :stop],
        measurement: :input_tokens,
        keep: &real_call?/1,
        tags: [:kind]
      ),
      sum("llm.call.output_tokens",
        event_name: [:uform, :llm, :call, :stop],
        measurement: :output_tokens,
        keep: &real_call?/1,
        tags: [:kind]
      ),
      counter("llm.call.failures",
        event_name: [:uform, :llm, :call, :stop],
        keep: &(real_call?(&1) and &1[:outcome] == :error),
        tags: [:reason],
        tag_values: &llm_tags/1
      ),

      # VM Metrics
      summary("vm.memory.total", unit: {:byte, :kilobyte}),
      summary("vm.total_run_queue_lengths.total"),
      summary("vm.total_run_queue_lengths.cpu"),
      summary("vm.total_run_queue_lengths.io")
    ]
  end

  # Tags a reporter can show: a missing value would be dropped, so make it a string.
  # Every injected fault carries the chaos adapter's model.
  defp real_call?(metadata), do: metadata[:model] != "chaos"

  defp llm_tags(metadata) do
    Map.new(metadata, fn {k, v} -> {k, if(is_nil(v), do: "none", else: v)} end)
  end

  defp periodic_measurements do
    [
      # A module, function and arguments to be invoked periodically.
      # This function must call :telemetry.execute/3 and a metric must be added above.
      # {UformWeb, :count_users, []}
    ]
  end
end
