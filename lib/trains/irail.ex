defmodule Bonfire.Click.Trains.IRail do
  @moduledoc """
  Asks the free iRail API (https://docs.irail.be) about Belgian trains: the station list, the trains between two stations, and one train's live stops. Answers are read by `Bonfire.Click.Trains.IRail.Parse`.

  Kind to iRail, which is run by volunteers and allows 3 requests a second: the station list is kept for a day, a search for trains for 5 minutes, and one train's live state for a minute (`live_cache_ttl`), shared by everyone looking at it. Nothing is fetched in the background.
  """
  use Bonfire.Common.Utils
  import Untangle

  alias Bonfire.Click.Trains.BrusselsTime
  alias Bonfire.Click.Trains.IRail.Parse
  alias Bonfire.Common.Cache

  @day 24 * 60 * 60 * 1000
  @five_minutes 5 * 60 * 1000
  @minute 60 * 1000

  @doc "All Belgian stations, as `[%{id, name, standard_name}]`, kept for a day. `[]` when iRail cannot be reached."
  def stations do
    case cached("stations:" <> lang(), @day, fn -> fetch("/stations/", []) end) do
      {:ok, json} -> Parse.stations(json)
      _ -> []
    end
  end

  @doc """
  The journeys from one station to another that arrive by `at` (a UTC `DateTime`), or with `timesel: :departure`, that leave from `at` on, as `{:ok, journeys}` (see `Parse.connections/1`), or `{:error, reason}`.
  """
  def connections(from_id, to_id, at, opts \\ [])

  def connections(from_id, to_id, %DateTime{} = at, opts)
      when is_binary(from_id) and is_binary(to_id) do
    {date, time} = BrusselsTime.irail_date_time(at)
    timesel = if opts[:timesel] == :departure, do: "departure", else: "arrival"

    params = [
      from: from_id,
      to: to_id,
      date: date,
      time: time,
      timesel: timesel,
      results: 6
    ]

    with {:ok, json} <-
           cached("connections:#{from_id}:#{to_id}:#{date}#{time}:#{timesel}", @five_minutes, fn ->
             fetch("/connections/", params)
           end) do
      {:ok, Parse.connections(json)}
    end
  end

  def connections(_, _, _, _), do: {:error, :invalid}

  @doc """
  One train's live state at the stations a person gets on and off (see `Parse.vehicle_status/3`), or nil when it cannot be known now.
  """
  def vehicle_status(vehicle_id, %Date{} = date, from_station_id, to_station_id) do
    ttl = Bonfire.Common.Config.get([Bonfire.Click.Trains, :live_cache_ttl], @minute)
    irail_date = BrusselsTime.irail_date(date)

    case cached("vehicle:#{vehicle_id}:#{irail_date}", ttl, fn ->
           fetch("/vehicle/", id: vehicle_id, date: irail_date)
         end) do
      {:ok, json} -> Parse.vehicle_status(json, from_station_id, to_station_id)
      _ -> nil
    end
  end

  # one answer per key, kept for `ttl`; failures are not kept, so the next look tries again
  defp cached(key, ttl, fun) do
    key = "bonfire_click:irail:" <> key

    case Cache.get(key) do
      {:ok, {:ok, _} = hit} ->
        hit

      _ ->
        with {:ok, _} = result <- fun.() do
          Cache.put(key, result, expire: ttl)
          result
        end
    end
  end

  defp fetch(path, params) do
    base = Bonfire.Common.Config.get([Bonfire.Click.Trains, :api_base], "https://api.irail.be/v1")
    query = URI.encode_query(params ++ [format: "json", lang: lang()])
    url = base <> path <> "?" <> query

    with {:ok, body} <- Bonfire.Common.HTTP.get_body(url, headers(), follow_redirects: 2),
         {:ok, json} <- Jason.decode(body) do
      {:ok, json}
    else
      error ->
        warn(error, "Could not get an answer from iRail for #{path}")
        {:error, :unavailable}
    end
  end

  # iRail asks apps to say who they are, so it can reach them rather than block them
  defp headers do
    host = Bonfire.Common.URIs.base_url()
    [{"user-agent", "Click/0.1 (#{host}; Bonfire)"}, {"accept", "application/json"}]
  end

  # station names in the person's language where iRail has it (nl, fr, en, de)
  defp lang do
    case Bonfire.Common.Localise.get_locale_id() |> to_string() |> String.slice(0, 2) do
      lang when lang in ["nl", "fr", "en", "de"] -> lang
      _ -> "en"
    end
  rescue
    _ -> "en"
  end
end
