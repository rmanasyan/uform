defmodule UformWeb.CoachCallsTest do
  use ExUnit.Case, async: true

  alias Phoenix.LiveView.Socket
  alias Uform.Coach.Result
  alias UformWeb.CoachCalls

  @shown %Result{status: :ai, value: ["Shown"]}
  @fresh %Result{status: :ai, value: ["Fresh"]}
  @standard %Result{status: :fallback, value: ["Standard"], reason: :unavailable}

  defp socket(notes \\ %{}, connected? \\ false) do
    %Socket{transport_pid: if(connected?, do: self())}
    |> Phoenix.Component.assign(:notes, notes)
  end

  defp never, do: flunk("on_exit must not run")

  describe "ask/4" do
    test "marks the id as asking, keeping what it shows" do
      assert CoachCalls.ask(socket(), :notes, "a", fn -> {:ok, @fresh} end).assigns.notes ==
               %{"a" => :loading}

      assert CoachCalls.ask(socket(%{"a" => @shown}), :notes, "a", fn -> {:ok, @fresh} end).assigns.notes ==
               %{"a" => {:loading, @shown}}
    end

    test "runs the call on a connected socket" do
      test = self()

      CoachCalls.ask(socket(%{}, true), :notes, "a", fn ->
        send(test, :asked)
        {:ok, @fresh}
      end)

      assert_receive :asked
    end
  end

  describe "hold/2" do
    test "a call that answers at once still takes the hold, and gives its answer" do
      held = CoachCalls.hold(fn -> {:ok, @standard} end, 60)

      {micros, answer} = :timer.tc(held)

      assert answer == {:ok, @standard}
      assert micros >= 60_000
    end

    test "a call that raises still takes the hold before it fails" do
      held = CoachCalls.hold(fn -> raise "coach bug" end, 60)

      {micros, :raised} =
        :timer.tc(fn ->
          try do
            held.()
          rescue
            RuntimeError -> :raised
          end
        end)

      assert micros >= 60_000
    end

    test "a hold of 0 runs the call as it is" do
      assert CoachCalls.hold(fn -> :answer end, 0).() == :answer
    end
  end

  test "asking?/3 is true only while the id's call runs" do
    s = socket(%{"a" => :loading, "b" => {:loading, @shown}, "c" => @shown})

    assert CoachCalls.asking?(s, :notes, "a")
    assert CoachCalls.asking?(s, :notes, "b")
    refute CoachCalls.asking?(s, :notes, "c")
    refute CoachCalls.asking?(s, :notes, "missing")
  end

  describe "settle/5" do
    test "shows a result" do
      s =
        CoachCalls.settle(socket(%{"a" => :loading}), :notes, "a", {:ok, {:ok, @fresh}}, &never/0)

      assert s.assigns.notes == %{"a" => @fresh}
    end

    test "shows nothing for an id that is gone" do
      s =
        CoachCalls.settle(
          socket(%{"a" => {:loading, @shown}, "b" => @shown}),
          :notes,
          "a",
          {:ok, {:error, :not_found}},
          &never/0
        )

      assert s.assigns.notes == %{"b" => @shown}
    end

    test "a crashed call shows what on_exit gives" do
      s = socket(%{"a" => :loading})

      assert CoachCalls.settle(s, :notes, "a", {:exit, :boom}, fn -> {:ok, @standard} end).assigns.notes ==
               %{"a" => @standard}

      assert CoachCalls.settle(s, :notes, "a", {:exit, :boom}, fn -> {:error, :not_found} end).assigns.notes ==
               %{}
    end
  end

  test "loading?/1 and asking/1 describe a call in flight" do
    assert CoachCalls.loading?(:loading)
    assert CoachCalls.loading?({:loading, @shown})
    refute CoachCalls.loading?(@shown)
    refute CoachCalls.loading?(nil)

    assert CoachCalls.asking(nil) == :loading
    assert CoachCalls.asking(@shown) == {:loading, @shown}
    assert CoachCalls.asking({:loading, @shown}) == {:loading, @shown}
  end
end
