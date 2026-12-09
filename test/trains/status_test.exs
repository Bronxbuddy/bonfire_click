defmodule Bonfire.Click.Trains.StatusTest do
  use ExUnit.Case, async: true

  alias Bonfire.Click.Trains.Status

  @dep ~U[2026-12-09 17:04:00Z]
  @arr ~U[2026-12-09 18:04:00Z]

  test "live times are fetched from 3 hours before until after arrival" do
    trip = %{departs_at: @dep, arrives_at: @arr}
    refute Status.live_window?(trip, DateTime.add(@dep, -4 * 3600))
    assert Status.live_window?(trip, DateTime.add(@dep, -3 * 3600))
    assert Status.live_window?(trip, @arr)
    refute Status.live_window?(trip, DateTime.add(@arr, 3 * 3600))
  end

  test "describes a late train on a changed platform" do
    assert Status.describe(%{departure_delay: 6, platform: "5", platform_changed: true, left: false}) ==
             [{:warning, :late, [minutes: 6]}, {:warning, :platform_changed, [platform: "5"]}]
  end

  test "describes an on-time train that left" do
    assert Status.describe(%{departure_delay: 0, platform: "4", platform_changed: false, left: true}) ==
             [{:ok, :on_time, []}, {:ok, :platform, [platform: "4"]}, {:ok, :left, []}]
  end

  test "a cancelled train says only that" do
    assert Status.describe(%{canceled: true, departure_delay: 5}) == [{:error, :cancelled, []}]
  end

  test "no live data says nothing" do
    assert Status.describe(nil) == []
  end
end
