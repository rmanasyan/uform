defmodule UformWeb.LocalDateTest do
  use ExUnit.Case, async: true

  alias UformWeb.LocalDate

  doctest LocalDate

  @utc ~D[2026-12-05]

  test "accepts a date within one day of UTC (any time zone)" do
    assert LocalDate.from_param("2026-12-06", @utc) == ~D[2026-12-06]
    assert LocalDate.from_param("2026-12-04", @utc) == ~D[2026-12-04]
  end

  test "falls back to the UTC date for anything else" do
    for value <- ["2026-12-08", "garbage", nil, 42] do
      assert LocalDate.from_param(value, @utc) == @utc
    end
  end
end
