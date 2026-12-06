defmodule Uform.LLM.CircuitTest do
  use ExUnit.Case, async: true

  alias Uform.LLM.Circuit

  setup do
    name = :"circuit_test_#{System.unique_integer([:positive])}"
    :ok = Circuit.install(name)
    {:ok, name: name}
  end

  test "two melts leave it closed, a third blows it, reset closes it", %{name: name} do
    assert Circuit.ask(name) == :ok
    Circuit.melt(name)
    Circuit.melt(name)
    assert Circuit.ask(name) == :ok
    Circuit.melt(name)
    assert Circuit.ask(name) == :blown
    assert Circuit.reset(name) == :ok
    assert Circuit.ask(name) == :ok
  end

  test "ask installs a missing fuse" do
    name = :"circuit_missing_#{System.unique_integer([:positive])}"
    assert Circuit.ask(name) == :ok
  end
end
