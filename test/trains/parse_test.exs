defmodule Bonfire.Click.Trains.IRail.ParseTest do
  use ExUnit.Case, async: true

  alias Bonfire.Click.Trains.IRail.Parse
  alias Bonfire.Click.Trains.IRailFixtures, as: F

  describe "stations/1" do
    test "reads id and names, leaves out stations without an id, sorts by name" do
      stations = Parse.stations(F.stations())
      assert length(stations) == 5
      assert hd(stations).name == "Aalst"

      assert %{id: "BE.NMBS.008813003", standard_name: "Brussel-Centraal/Bruxelles-Central"} =
               Enum.find(stations, &(&1.name == "Brussels-Central"))
    end

    test "an unexpected answer gives no stations" do
      assert Parse.stations(%{"error" => 404}) == []
      assert Parse.stations(nil) == []
    end
  end

  describe "connections/1" do
    test "reads a direct journey as one leg, with delays in minutes" do
      [direct | _] = Parse.connections(F.connections())

      assert direct.changes == 0
      assert direct.departs_at == DateTime.from_unix!(F.departure_unix())

      assert [
               %{
                 vehicle_id: "BE.NMBS.IC2412",
                 vehicle_name: "IC 2412",
                 from_station_id: "BE.NMBS.008892007",
                 from_station_name: "Gent-Sint-Pieters",
                 to_station_name: "Leuven",
                 departure_delay: 6,
                 arrival_delay: 4,
                 departure_platform: "4",
                 canceled: false,
                 direction: "Genk"
               }
             ] = direct.legs
    end

    test "reads a journey with a change as one leg per train" do
      [_, change] = Parse.connections(F.connections())
      assert change.changes == 1

      assert [first, second] = change.legs
      assert first.vehicle_name == "IC 1532"
      assert first.to_station_name == "Brussels-Central"
      assert first.arrival_delay == 2
      assert second.vehicle_id == "BE.NMBS.S2045"
      assert second.from_station_name == "Brussels-Central"
      assert second.departure_platform == "5"
      assert second.to_station_name == "Leuven"
      assert change.arrives_at == second.arrives_at
    end

    test "leaves out cancelled journeys" do
      assert length(Parse.connections(F.connections())) == 2
    end

    test "takes a single connection sent without a list" do
      assert [_] = Parse.connections(%{"connection" => F.direct()})
    end

    test "leaves out a journey missing a time" do
      broken = put_in(F.direct(), ["departure", "time"], nil)
      assert Parse.connections(%{"connection" => [broken]}) == []
    end
  end

  describe "vehicle_status/3" do
    test "reads the delay, platform change and progress at the person's stations" do
      status = Parse.vehicle_status(F.vehicle(), "BE.NMBS.008892007", "BE.NMBS.008833001")

      assert status == %{
               canceled: false,
               departure_delay: 6,
               platform: "5",
               platform_changed: true,
               left: false,
               arrival_delay: 4,
               arrived: false
             }
    end

    test "is nil when the train does not stop where the person gets on" do
      assert Parse.vehicle_status(F.vehicle(), "BE.NMBS.008841004", "BE.NMBS.008833001") == nil
    end
  end

  describe "vehicle_name/2" do
    test "makes a name from the id when iRail gives none" do
      assert Parse.vehicle_name(nil, "BE.NMBS.IC2412") == "IC 2412"
      assert Parse.vehicle_name(%{"shortname" => ""}, "BE.NMBS.S12045") == "S 12045"
      assert Parse.vehicle_name(nil, "EUR9311") == "EUR 9311"
    end
  end
end
