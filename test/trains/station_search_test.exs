defmodule Bonfire.Click.Trains.StationSearchTest do
  use ExUnit.Case, async: true

  alias Bonfire.Click.Trains.StationSearch
  alias Bonfire.Click.Trains.IRail.Parse
  alias Bonfire.Click.Trains.IRailFixtures, as: F

  setup do
    {:ok, stations: Parse.stations(F.stations())}
  end

  defp names(stations, q), do: stations |> StationSearch.search(q) |> Enum.map(& &1.name)

  test "ignores capitals, accents, spaces and dashes", %{stations: s} do
    assert names(s, "sint pieters") == ["Gent-Sint-Pieters"]
    assert names(s, "liege") == ["Liège-Guillemins"]
    assert names(s, "LEUVEN") == ["Leuven"]
  end

  test "finds stations by their official name too", %{stations: s} do
    assert names(s, "brussel") == ["Brussels-Central"]
    assert names(s, "bruxelles") == ["Brussels-Central"]
  end

  test "names starting with the text come first", %{stations: s} do
    stations = s ++ [%{id: "x", name: "Ghent Dampoort", standard_name: "Gent-Dampoort"}]
    stations = stations ++ [%{id: "y", name: "Sint-Gentiaan", standard_name: "Sint-Gentiaan"}]
    assert names(stations, "gent") == ["Gent-Sint-Pieters", "Ghent Dampoort", "Sint-Gentiaan"]
  end

  test "needs at least 2 letters", %{stations: s} do
    assert names(s, "g") == []
    assert names(s, nil) == []
  end
end
