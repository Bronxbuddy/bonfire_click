defmodule Bonfire.Click.Trains.IRail.Parse do
  @moduledoc """
  Turns iRail's JSON answers (already decoded into maps) into the plain maps Click uses. Kept apart from the HTTP calls, with no dependencies, so that when iRail changes how it answers, this file and its tests are all that need updating.

  iRail sends numbers, times and flags as strings (`"1765300000"`, `"360"`, `"0"`/`"1"`), and lists of one item sometimes as the item alone; every reader here accepts both.
  """

  @doc """
  The stations from `/v1/stations`, as `[%{id: "BE.NMBS.008892007", name: "Gent-Sint-Pieters"}]`, sorted by name. Stations without an id or a name are left out.
  """
  def stations(%{"station" => stations}) do
    stations
    |> as_list()
    |> Enum.flat_map(fn s ->
      case {str(s["id"]), str(s["standardname"]) || str(s["name"])} do
        {id, name} when is_binary(id) and is_binary(name) ->
          [%{id: id, name: str(s["name"]) || name, standard_name: name}]

        _ ->
          []
      end
    end)
    |> Enum.sort_by(& &1.name)
  end

  def stations(_), do: []

  @doc """
  The journeys from `/v1/connections`, each as a list of legs (one per train, more than one when there are changes):

      %{
        departs_at: ~U[...], arrives_at: ~U[...], changes: 0,
        legs: [%{vehicle_id: "BE.NMBS.IC2412", vehicle_name: "IC 2412",
                 from_station_id: ..., from_station_name: ..., departs_at: ~U[...], departure_delay: 0, departure_platform: "4",
                 to_station_id: ..., to_station_name: ..., arrives_at: ~U[...], arrival_delay: 0,
                 canceled: false, direction: "Brussels Airport"}]
      }

  A journey that is cancelled, or whose legs cannot all be read, is left out.
  """
  def connections(%{"connection" => connections}) do
    connections
    |> as_list()
    |> Enum.flat_map(fn c ->
      case connection(c) do
        nil -> []
        journey -> [journey]
      end
    end)
  end

  def connections(_), do: []

  defp connection(%{"departure" => dep, "arrival" => arr} = c) do
    vias =
      case c["vias"] do
        %{"via" => via} -> as_list(via)
        _ -> []
      end

    # the points a person passes: where they start, each change, where they end
    # leg n goes from point n (leaving) to point n+1 (arriving)
    starts = [dep | Enum.map(vias, &via_departure/1)]
    ends = Enum.map(vias, &via_arrival/1) ++ [arr]

    legs = Enum.zip_with(starts, ends, &leg/2)

    cond do
      legs == [] or Enum.any?(legs, &is_nil/1) -> nil
      Enum.any?(legs, & &1.canceled) -> nil
      true ->
        %{
          departs_at: hd(legs).departs_at,
          arrives_at: List.last(legs).arrives_at,
          changes: length(legs) - 1,
          legs: legs
        }
    end
  end

  defp connection(_), do: nil

  # a via's own station and vehicle are given beside its arrival and departure; merge them in so each half reads like the journey's own departure and arrival
  defp via_departure(via) do
    Map.merge(
      %{"station" => via["station"], "stationinfo" => via["stationinfo"], "vehicle" => via["vehicle"], "vehicleinfo" => via["vehicleinfo"]},
      drop_nil(via["departure"] || %{})
    )
  end

  defp via_arrival(via) do
    Map.merge(
      %{"station" => via["station"], "stationinfo" => via["stationinfo"]},
      drop_nil(via["arrival"] || %{})
    )
  end

  defp leg(from, to) do
    vehicle_id = str(from["vehicle"]) || str(get_in_map(from, ["vehicleinfo", "@id"]))
    departs_at = time(from["time"])
    arrives_at = time(to["time"])
    from_station = station(from)
    to_station = station(to)

    if vehicle_id && departs_at && arrives_at && from_station && to_station do
      %{
        vehicle_id: vehicle_id,
        vehicle_name: vehicle_name(from["vehicleinfo"], vehicle_id),
        from_station_id: from_station.id,
        from_station_name: from_station.name,
        departs_at: departs_at,
        departure_delay: minutes(from["delay"]),
        departure_platform: platform(from),
        to_station_id: to_station.id,
        to_station_name: to_station.name,
        arrives_at: arrives_at,
        arrival_delay: minutes(to["delay"]),
        canceled: flag(from["canceled"]) or flag(to["canceled"]),
        direction: direction(from["direction"])
      }
    end
  end

  @doc """
  The live state of one train from `/v1/vehicle`, at the stations a person gets on and off:

      %{canceled: false, departure_delay: 6, platform: "4", platform_changed: false, left: false,
        arrival_delay: 4, arrived: false}

  `nil` when the train does not stop at the station they get on at (the train was changed, or the answer is not for this train).
  """
  def vehicle_status(%{"stops" => %{"stop" => stops}}, from_station_id, to_station_id) do
    stops = as_list(stops)
    from = Enum.find(stops, &(stop_station_id(&1) == from_station_id))
    to = Enum.find(stops, &(stop_station_id(&1) == to_station_id))

    if from do
      %{
        canceled: flag(from["departureCanceled"]) or flag(from["canceled"]),
        departure_delay: minutes(from["departureDelay"] || from["delay"]),
        platform: platform(from),
        platform_changed: platform_changed?(from),
        left: flag(from["left"]),
        arrival_delay: to && minutes(to["arrivalDelay"] || to["delay"]),
        arrived: (to && flag(to["arrived"])) || false
      }
    end
  end

  def vehicle_status(_, _, _), do: nil

  @doc "A train's name for people, such as \"IC 2412\", from iRail's `vehicleinfo`, or made from its id (`BE.NMBS.IC2412`) when there is none."
  def vehicle_name(%{"shortname" => short}, _id) when is_binary(short) and short != "",
    do: short

  def vehicle_name(_info, id) when is_binary(id) do
    code = id |> String.split(".") |> List.last()

    case Regex.run(~r/^([A-Z]+)(\d+)$/, code) do
      [_, kind, number] -> kind <> " " <> number
      _ -> code
    end
  end

  def vehicle_name(_info, _id), do: nil

  # readers

  defp station(point) do
    info = point["stationinfo"] || %{}
    id = str(info["id"])
    name = str(point["station"]) || str(info["name"]) || str(info["standardname"])
    if id && name, do: %{id: id, name: name}
  end

  defp stop_station_id(stop), do: str(get_in_map(stop, ["stationinfo", "id"]))

  defp platform(point) do
    str(point["platform"]) || str(get_in_map(point, ["platforminfo", "name"]))
  end

  # iRail marks a platform that is not the planned one with `normal: "0"`
  defp platform_changed?(point) do
    case get_in_map(point, ["platforminfo", "normal"]) do
      nil -> false
      normal -> not flag(normal)
    end
  end

  defp direction(%{"name" => name}), do: str(name)
  defp direction(name), do: str(name)

  @doc false
  def time(nil), do: nil

  def time(value) do
    case int(value) do
      nil -> nil
      seconds -> DateTime.from_unix!(seconds)
    end
  end

  # iRail gives delays in seconds; people read minutes
  defp minutes(value), do: div(int(value) || 0, 60)

  defp flag(value) when value in [true, 1, "1", "true"], do: true
  defp flag(_), do: false

  defp int(n) when is_integer(n), do: n

  defp int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp int(_), do: nil

  defp str(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp str(n) when is_integer(n), do: Integer.to_string(n)
  defp str(_), do: nil

  defp as_list(list) when is_list(list), do: list
  defp as_list(nil), do: []
  defp as_list(one), do: [one]

  defp get_in_map(map, [key | rest]) when is_map(map), do: get_in_map(Map.get(map, key), rest)
  defp get_in_map(value, []), do: value
  defp get_in_map(_, _), do: nil

  defp drop_nil(map), do: map |> Enum.reject(fn {_, v} -> is_nil(v) end) |> Map.new()
end
