defmodule Bonfire.Click.Trains.StationSearch do
  @moduledoc """
  Finds stations by what a person types, in the station list Click already holds, so typing makes no request to iRail. Ignores capitals, accents, spaces and dashes ("sint pieters" finds Gent-Sint-Pieters, "liege" finds Liège-Guillemins), and puts names that start with what was typed first.
  """

  @doc "Up to `limit` stations matching `query`. Fewer than 2 letters finds nothing."
  def search(stations, query, limit \\ 8)

  def search(stations, query, limit) when is_binary(query) do
    q = normalize(query)

    if String.length(q) < 2 do
      []
    else
      stations
      |> Enum.flat_map(fn station ->
        names = Enum.uniq([normalize(station.name), normalize(station[:standard_name] || "")])

        cond do
          Enum.any?(names, &String.starts_with?(&1, q)) -> [{0, station}]
          Enum.any?(names, &String.contains?(&1, q)) -> [{1, station}]
          true -> []
        end
      end)
      |> Enum.sort_by(fn {rank, station} -> {rank, station.name} end)
      |> Enum.take(limit)
      |> Enum.map(&elem(&1, 1))
    end
  end

  def search(_stations, _query, _limit), do: []

  @doc false
  def normalize(text) do
    text
    |> :unicode.characters_to_nfd_binary()
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/[\s\-'’\/.()]+/u, "")
  end
end
