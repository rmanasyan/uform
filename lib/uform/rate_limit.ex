defmodule Uform.RateLimit do
  @moduledoc """
  The app's rate limiter: Hammer's ETS backend, started in the supervision
  tree. Counts live in memory on this node, so a restart clears them, which is
  fine for one instance.

  Limits are configured as `config :uform, :rate_limits, name: {count, window_ms}`
  and read with `limit/1`; a `nil` limit means "off".
  """

  use Hammer, backend: :ets

  @doc """
  Counts one hit on `key` against the configured limit `name`. Returns `:ok`
  when allowed (or when the limit is off) and `:deny` when the limit is spent.
  """
  @spec check(atom(), String.t()) :: :ok | :deny
  def check(name, key) do
    case limit(name) do
      {count, window_ms} ->
        case hit("#{name}:#{key}", window_ms, count) do
          {:allow, _count} -> :ok
          {:deny, _retry_ms} -> :deny
        end

      nil ->
        :ok
    end
  end

  @doc "The configured `{count, window_ms}` for `name`, or `nil` when it is off."
  @spec limit(atom()) :: {pos_integer(), pos_integer()} | nil
  def limit(name), do: :uform |> Application.get_env(:rate_limits, []) |> Keyword.get(name)
end
