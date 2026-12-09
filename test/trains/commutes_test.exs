defmodule Bonfire.Click.Trains.CommutesTest do
  @moduledoc "Commutes with no plan, shared with circles, against the database. The iRail answers come from `IRailFixtures` (moved to the future so they count as upcoming)."
  use Bonfire.Click.DataCase, async: false

  import Bonfire.Me.Fake
  alias Bonfire.Boundaries.Circles
  alias Bonfire.Click.Trains
  alias Bonfire.Click.Trains.IRail.Parse
  alias Bonfire.Click.Trains.IRailFixtures, as: F

  setup do
    previous = Bonfire.Common.Config.get([Bonfire.Click.Trains, :enabled], false)
    Bonfire.Common.Config.put([Bonfire.Click.Trains, :enabled], true)
    on_exit(fn -> Bonfire.Common.Config.put([Bonfire.Click.Trains, :enabled], previous) end)

    lotte = fake_user!()
    jens = fake_user!()
    stranger = fake_user!()

    {:ok, lommel} = Circles.create(lotte, %{named: %{name: "Lommel friends"}})
    {:ok, _} = Circles.add_to_circles(jens, lommel)

    {:ok, lotte: lotte, jens: jens, stranger: stranger, lommel: lommel, journey: tomorrow(F.direct())}
  end

  # the fixture's journey, a day from now
  defp tomorrow(connection) do
    [journey] = Parse.connections(%{"connection" => [connection]})
    shift = DateTime.diff(DateTime.add(DateTime.utc_now(), 86_400, :second), journey.departs_at)
    move = &DateTime.add(&1, shift, :second)

    legs = Enum.map(journey.legs, &%{&1 | departs_at: move.(&1.departs_at), arrives_at: move.(&1.arrives_at)})
    %{journey | legs: legs, departs_at: move.(journey.departs_at), arrives_at: move.(journey.arrives_at)}
  end

  test "a commute shared with a circle is seen by its members, not others", ctx do
    {:ok, _} = Trains.save_commute(ctx.lotte, ctx.journey, "circles", [ctx.lommel.id])

    assert [%{vehicle_name: "IC 2412", trips: [trip]}] = Trains.commutes(ctx.jens).trains
    assert trip.user_id == ctx.lotte.id
    assert Trains.commutes(ctx.stranger).trains == []

    assert [%{from_station_name: "Gent-Sint-Pieters", to_station_name: "Leuven", companions: []}] =
             Trains.commutes(ctx.jens).journeys
  end

  test "an only-me commute is seen by its owner alone", ctx do
    {:ok, _} = Trains.save_commute(ctx.lotte, ctx.journey, "only_me")
    assert [%{visibility: "only_me"}] = Trains.commutes(ctx.lotte).mine
    assert Trains.commutes(ctx.jens).trains == []
  end

  test "removing someone from the circle hides it from them at once", ctx do
    {:ok, _} = Trains.save_commute(ctx.lotte, ctx.journey, "circles", [ctx.lommel.id])
    {:ok, _} = Circles.remove_from_circles(ctx.jens, ctx.lommel)
    assert Trains.commutes(ctx.jens).trains == []
  end

  test "someone else's circle cannot be picked", ctx do
    {:ok, jens_circle} = Circles.create(ctx.jens, %{named: %{name: "Jens's circle"}})
    {:ok, _} = Circles.add_to_circles(ctx.stranger, jens_circle)

    {:ok, [trip]} = Trains.save_commute(ctx.lotte, ctx.journey, "circles", [jens_circle.id])
    assert trip.visibility == "only_me" and trip.circle_ids == []
    assert Trains.commutes(ctx.stranger).trains == []
  end

  test "a commute can be removed", ctx do
    {:ok, _} = Trains.save_commute(ctx.lotte, ctx.journey, "circles", [ctx.lommel.id])
    assert [%{journey_id: journey_id}] = Trains.commutes(ctx.lotte).mine
    :ok = Trains.remove_commute(ctx.lotte, journey_id)
    assert Trains.commutes(ctx.lotte).mine == []
  end
end
