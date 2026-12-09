defmodule Bonfire.Click.Trains.IRailFixtures do
  @moduledoc """
  iRail answers as they arrive once decoded from JSON (strings for numbers and flags), shaped after the examples in iRail's documentation (https://docs.irail.be). Used by the tests so they run without the internet.

  If iRail changes its answers, update these to a fresh real answer and see which tests fail.
  """

  # 9 Dec 2026, 18:04 Belgian time (17:04 UTC)
  @dep 1_796_835_840

  def departure_unix, do: @dep

  def stations do
    %{
      "version" => "1.3",
      "timestamp" => "1796800000",
      "station" => [
        station("BE.NMBS.008892007", "Gent-Sint-Pieters", "Gent-Sint-Pieters"),
        station("BE.NMBS.008813003", "Brussels-Central", "Brussel-Centraal/Bruxelles-Central"),
        station("BE.NMBS.008833001", "Leuven", "Leuven"),
        station("BE.NMBS.008841004", "Liège-Guillemins", "Liège-Guillemins"),
        station("BE.NMBS.008895000", "Aalst", "Aalst"),
        # no id: left out
        %{"name" => "Nowhere", "standardname" => "Nowhere"}
      ]
    }
  end

  def station(id, name, standard) do
    %{
      "id" => id,
      "@id" => "http://irail.be/stations/NMBS/" <> String.replace(id, "BE.NMBS.", ""),
      "locationX" => "3.7",
      "locationY" => "51.0",
      "name" => name,
      "standardname" => standard
    }
  end

  defp stationinfo(id, name), do: %{"id" => id, "name" => name, "standardname" => name}

  defp vehicleinfo(id, short) do
    %{"name" => id, "shortname" => short, "@id" => "http://irail.be/vehicle/" <> id}
  end

  @doc "Two journeys from Gent-Sint-Pieters to Leuven: one direct, one with a change at Brussels-Central; and one cancelled."
  def connections do
    %{
      "version" => "1.3",
      "timestamp" => "1796830000",
      "connection" => [direct(), with_change(), cancelled()]
    }
  end

  def direct do
    %{
      "id" => "0",
      "departure" => %{
        "delay" => "360",
        "station" => "Gent-Sint-Pieters",
        "stationinfo" => stationinfo("BE.NMBS.008892007", "Gent-Sint-Pieters"),
        "time" => to_string(@dep),
        "vehicle" => "BE.NMBS.IC2412",
        "vehicleinfo" => vehicleinfo("BE.NMBS.IC2412", "IC 2412"),
        "platform" => "4",
        "platforminfo" => %{"name" => "4", "normal" => "1"},
        "canceled" => "0",
        "left" => "0",
        "direction" => %{"name" => "Genk"}
      },
      "arrival" => %{
        "delay" => "240",
        "station" => "Leuven",
        "stationinfo" => stationinfo("BE.NMBS.008833001", "Leuven"),
        "time" => to_string(@dep + 3600),
        "vehicle" => "BE.NMBS.IC2412",
        "platform" => "7",
        "platforminfo" => %{"name" => "7", "normal" => "1"},
        "canceled" => "0",
        "arrived" => "0"
      },
      "duration" => "3600"
    }
  end

  def with_change do
    %{
      "id" => "1",
      "departure" => %{
        "delay" => "0",
        "station" => "Gent-Sint-Pieters",
        "stationinfo" => stationinfo("BE.NMBS.008892007", "Gent-Sint-Pieters"),
        "time" => to_string(@dep + 600),
        "vehicle" => "BE.NMBS.IC1532",
        "vehicleinfo" => vehicleinfo("BE.NMBS.IC1532", "IC 1532"),
        "platform" => "9",
        "canceled" => "0"
      },
      "arrival" => %{
        "delay" => "0",
        "station" => "Leuven",
        "stationinfo" => stationinfo("BE.NMBS.008833001", "Leuven"),
        "time" => to_string(@dep + 4800),
        "vehicle" => "BE.NMBS.S2045",
        "canceled" => "0"
      },
      "vias" => %{
        "number" => "1",
        "via" => [
          %{
            "id" => "0",
            "arrival" => %{
              "time" => to_string(@dep + 2700),
              "platform" => "3",
              "delay" => "120",
              "canceled" => "0"
            },
            "departure" => %{
              "time" => to_string(@dep + 3000),
              "platform" => "5",
              "delay" => "0",
              "canceled" => "0"
            },
            "timebetween" => "300",
            "station" => "Brussels-Central",
            "stationinfo" => stationinfo("BE.NMBS.008813003", "Brussels-Central"),
            "vehicle" => "BE.NMBS.S2045",
            "vehicleinfo" => vehicleinfo("BE.NMBS.S2045", "S 2045")
          }
        ]
      }
    }
  end

  def cancelled do
    direct()
    |> Map.put("id", "2")
    |> put_in(["departure", "canceled"], "1")
  end

  @doc "The live stops of IC 2412: 6 minutes late at Gent-Sint-Pieters, on another platform than planned."
  def vehicle do
    %{
      "version" => "1.3",
      "timestamp" => "1796835000",
      "vehicle" => "BE.NMBS.IC2412",
      "vehicleinfo" => vehicleinfo("BE.NMBS.IC2412", "IC 2412"),
      "stops" => %{
        "number" => "3",
        "stop" => [
          stop("0", "BE.NMBS.008895000", "Aalst", @dep - 1200, "300", "1"),
          stop("1", "BE.NMBS.008892007", "Gent-Sint-Pieters", @dep, "360", "0")
          |> Map.put("platforminfo", %{"name" => "5", "normal" => "0"})
          |> Map.put("platform", "5"),
          stop("2", "BE.NMBS.008833001", "Leuven", @dep + 3600, "240", "0")
        ]
      }
    }
  end

  defp stop(id, station_id, name, time, delay, left) do
    %{
      "id" => id,
      "station" => name,
      "stationinfo" => stationinfo(station_id, name),
      "time" => to_string(time),
      "scheduledDepartureTime" => to_string(time),
      "scheduledArrivalTime" => to_string(time),
      "delay" => delay,
      "departureDelay" => delay,
      "arrivalDelay" => delay,
      "departureCanceled" => "0",
      "arrivalCanceled" => "0",
      "canceled" => "0",
      "left" => left,
      "arrived" => left,
      "isExtraStop" => "0",
      "platform" => "1",
      "platforminfo" => %{"name" => "1", "normal" => "1"}
    }
  end
end
