defmodule Bonfire.Click.TrainsTest do
  @moduledoc "Saving a train to a plan and who sees it, against the database. The iRail answers come from `IRailFixtures`, so no internet is needed."
  use Bonfire.Click.DataCase, async: false

  import Bonfire.Me.Fake
  alias Bonfire.Click.Trains
  alias Bonfire.Click.Trains.IRail.Parse
  alias Bonfire.Click.Trains.IRailFixtures, as: F
  alias Bonfire.Gatherings.{Events, RSVPs}

  setup do
    previous = Bonfire.Common.Config.get([Bonfire.Click.Trains, :enabled], false)
    Bonfire.Common.Config.put([Bonfire.Click.Trains, :enabled], true)
    on_exit(fn -> Bonfire.Common.Config.put([Bonfire.Click.Trains, :enabled], previous) end)

    host = fake_user!()
    anna = fake_user!()
    tom = fake_user!()
    maybe = fake_user!()

    {:ok, event} =
      Events.create(
        current_user: host,
        boundary: "public",
        membership: "open",
        event_attrs: %{
          post_content: %{name: "Board games in Leuven"},
          time_span: %{
            has_beginning: DateTime.add(DateTime.utc_now(), 3 * 3600, :second),
            has_end: DateTime.add(DateTime.utc_now(), 6 * 3600, :second)
          }
        }
      )

    {:ok, _} = RSVPs.answer(anna, event, :going)
    {:ok, _} = RSVPs.answer(tom, event, :going)
    {:ok, _} = RSVPs.answer(maybe, event, :interested)

    [direct, with_change] = Parse.connections(F.connections())

    {:ok,
     host: host, anna: anna, tom: tom, maybe: maybe, event: event, direct: direct, with_change: with_change}
  end

  test "is off unless turned on", %{anna: anna, event: event, direct: direct} do
    Bonfire.Common.Config.put([Bonfire.Click.Trains, :enabled], false)
    assert {:error, _} = Trains.save(anna, event, direct, "going")
  end

  test "only guests who are going can add a train", %{maybe: maybe, event: event, direct: direct} do
    assert {:error, _} = Trains.save(maybe, event, direct, "going")
  end

  test "a journey with a change is saved as one row per train", %{anna: anna, event: event, with_change: j} do
    assert {:ok, [first, second]} = Trains.save(anna, event, j, "only_me")
    assert first.leg == 0 and first.vehicle_name == "IC 1532"
    assert second.leg == 1 and second.vehicle_name == "S 2045"
  end

  test "saving again replaces the earlier journey", %{anna: anna, event: event, direct: d, with_change: j} do
    {:ok, _} = Trains.save(anna, event, j, "only_me")
    {:ok, _} = Trains.save(anna, event, d, "only_me")
    assert [%{vehicle_name: "IC 2412"}] = Trains.for_plan(anna, event).mine
  end

  test "an only-me train is seen by its owner alone", ctx do
    {:ok, _} = Trains.save(ctx.anna, ctx.event, ctx.direct, "only_me")

    assert [%{trips: [_]}] = Trains.for_plan(ctx.anna, ctx.event).trains
    assert Trains.for_plan(ctx.tom, ctx.event).trains == []
    assert Trains.for_plan(ctx.host, ctx.event).trains == []
  end

  test "a shared train is seen by guests who are going and the host, not by others", ctx do
    {:ok, _} = Trains.save(ctx.anna, ctx.event, ctx.direct, "going")
    {:ok, _} = Trains.save(ctx.tom, ctx.event, ctx.direct, "going")

    assert [%{vehicle_name: "IC 2412", trips: trips}] = Trains.for_plan(ctx.tom, ctx.event).trains
    assert Enum.map(trips, & &1.user_id) == [ctx.tom.id, ctx.anna.id]
    assert [_] = Trains.for_plan(ctx.host, ctx.event).trains
    assert Trains.for_plan(ctx.maybe, ctx.event).trains == []
  end

  test "changing who sees it applies at once", ctx do
    {:ok, _} = Trains.save(ctx.anna, ctx.event, ctx.direct, "going")
    {:ok, _} = Trains.set_visibility(ctx.anna, ctx.event, "only_me")
    assert Trains.for_plan(ctx.tom, ctx.event).trains == []
    assert {:error, _} = Trains.set_visibility(ctx.anna, ctx.event, "public")
  end

  test "saying Can't make it hides the train, and removes it on the next look", ctx do
    {:ok, _} = Trains.save(ctx.anna, ctx.event, ctx.direct, "going")
    {:ok, _} = RSVPs.answer(ctx.anna, ctx.event, :not_going)

    assert Trains.for_plan(ctx.tom, ctx.event).trains == []
    assert Trains.for_plan(ctx.anna, ctx.event).mine == []
  end
end
