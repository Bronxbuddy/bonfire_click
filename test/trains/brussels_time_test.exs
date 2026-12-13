defmodule Bonfire.Click.Trains.BrusselsTimeTest do
  use ExUnit.Case, async: true

  alias Bonfire.Click.Trains.BrusselsTime

  test "winter is one hour ahead of UTC" do
    assert BrusselsTime.clock(~U[2026-12-09 17:04:00Z]) == "18:04"
    assert BrusselsTime.irail_date_time(~U[2026-12-09 17:04:00Z]) == {"091226", "1804"}
  end

  test "summer is two hours ahead of UTC" do
    assert BrusselsTime.clock(~U[2026-07-01 08:30:00Z]) == "10:30"
  end

  test "switches on the last Sundays of March and October at 01:00 UTC" do
    # 2026: 29 March and 25 October
    assert BrusselsTime.offset_seconds(~U[2026-03-29 00:59:59Z]) == 3600
    assert BrusselsTime.offset_seconds(~U[2026-03-29 01:00:00Z]) == 7200
    assert BrusselsTime.offset_seconds(~U[2026-10-25 00:59:59Z]) == 7200
    assert BrusselsTime.offset_seconds(~U[2026-10-25 01:00:00Z]) == 3600
  end

  test "the local date can differ from the UTC date" do
    assert BrusselsTime.date(~U[2026-12-09 23:30:00Z]) == ~D[2026-12-10]
  end
end
