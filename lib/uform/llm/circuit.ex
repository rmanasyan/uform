defmodule Uform.LLM.Circuit do
  @moduledoc """
  A circuit breaker for the model API, on `:fuse`.

  Fuse tolerates `MaxR` melts in `MaxT`, so with 2 in 30 s the third melt blows
  the fuse, and it heals 30 s later. The facade melts it on transport-level
  failures only (see `Uform.LLM.Error.melts?/1`).
  """

  @options {{:standard, 2, 30_000}, {:reset, 30_000}}

  @doc "Installs the fuse `name` (replacing an existing one)."
  @spec install(atom()) :: :ok
  def install(name) do
    _ = :fuse.install(name, @options)
    :ok
  end

  @doc "`:ok` while the circuit is closed, `:blown` while it is open. Installs a missing fuse."
  @spec ask(atom()) :: :ok | :blown
  def ask(name) do
    case :fuse.ask(name, :sync) do
      :ok ->
        :ok

      :blown ->
        :blown

      {:error, :not_found} ->
        install(name)
        :ok
    end
  end

  @doc "Counts one failure against the circuit."
  @spec melt(atom()) :: :ok
  def melt(name) do
    :fuse.melt(name)
    :ok
  end

  @doc "Closes the circuit and forgets its melts."
  @spec reset(atom()) :: :ok
  def reset(name) do
    case :fuse.reset(name) do
      :ok -> :ok
      {:error, :not_found} -> install(name)
    end
  end
end
