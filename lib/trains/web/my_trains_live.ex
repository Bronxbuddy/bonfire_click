defmodule Bonfire.Click.Trains.Web.MyTrainsLive do
  @moduledoc """
  The "My trains" page (`/trains`): commutes with no plan. A person adds the train they take on a day ("Friday, Leuven to Lommel, after 16:00"), shares it with some of their circles if they want, and sees the trains friends shared with them this week, so they can take the same one.

  Not in any feed, and it sends no notifications. Who sees which train is decided by `Bonfire.Click.Trains`.
  """
  use Bonfire.UI.Common.Web, :surface_live_view

  alias Bonfire.Click.Trains
  alias Bonfire.Click.Trains.BrusselsTime
  alias Bonfire.Click.Trains.IRail
  alias Bonfire.Click.Trains.StationSearch
  alias Bonfire.Click.Trains.Status
  alias Bonfire.Click.Trains.Web.GettingThereLive

  on_mount {LivePlugs, [Bonfire.UI.Me.LivePlugs.LoadCurrentUser]}

  @hours Enum.to_list(5..23)

  def mount(_params, _session, socket) do
    if Trains.enabled?() do
      {:ok,
       socket
       |> assign(
         page: "trains",
         page_title: l("My trains"),
         back: true,
         no_index: true,
         circles: Trains.my_circles(current_user(socket))
       )
       |> reset_flow()
       |> load()}
    else
      {:ok,
       socket
       |> assign_error(l("Trains are not turned on here"))
       |> redirect_to("/")}
    end
  end

  defp reset_flow(socket) do
    assign(socket,
      flow: :closed,
      day: BrusselsTime.today(),
      hour: 16,
      from: nil,
      to: nil,
      from_query: "",
      to_query: "",
      suggestions: %{"from" => [], "to" => []},
      journeys: [],
      journey_index: nil,
      visibility: "only_me",
      picked_circles: MapSet.new()
    )
  end

  defp load(socket) do
    user = current_user(socket)
    %{mine: mine, trains: trains, journeys: shared} = Trains.commutes(user)

    assign(socket,
      mine: mine,
      trains: trains,
      shared: Trains.with_journey_live(shared),
      viewer_id: id(user)
    )
  end

  def handle_event("open_flow", _params, socket),
    do: {:noreply, assign(socket, flow: :stations)}

  def handle_event("close_flow", _params, socket), do: {:noreply, reset_flow(socket)}

  def handle_event("pick_day", %{"day" => day}, socket) do
    case Date.from_iso8601(day) do
      {:ok, date} ->
        if Date.diff(date, BrusselsTime.today()) in 0..13,
          do: {:noreply, assign(socket, day: date, journeys: [], journey_index: nil, flow: :stations)},
          else: {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("pick_hour", %{"hour" => hour}, socket) do
    case Integer.parse(hour) do
      {h, _} when h in @hours ->
        {:noreply, assign(socket, hour: h, journeys: [], journey_index: nil, flow: :stations)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("search_station", %{"_target" => [field | _]} = params, socket)
      when field in ["from", "to"] do
    query = params[field] || ""

    {:noreply,
     assign(socket,
       suggestions:
         Map.put(socket.assigns.suggestions, field, StationSearch.search(IRail.stations(), query)),
       "#{field}_query": query
     )}
  end

  def handle_event("search_station", _params, socket), do: {:noreply, socket}

  def handle_event("pick_station", %{"field" => field, "id" => station_id}, socket)
      when field in ["from", "to"] do
    case Enum.find(IRail.stations(), &(&1.id == station_id)) do
      nil ->
        {:noreply, socket}

      station ->
        {:noreply,
         assign(socket,
           "#{field}": station,
           "#{field}_query": station.name,
           suggestions: Map.put(socket.assigns.suggestions, field, []),
           journeys: [],
           journey_index: nil,
           flow: :stations
         )}
    end
  end

  def handle_event("find_trains", _params, %{assigns: %{from: %{id: from}, to: %{id: to}}} = socket)
      when from != to do
    case IRail.connections(from, to, leave_after(socket.assigns), timesel: :departure) do
      {:ok, [_ | _] = journeys} ->
        {:noreply, assign(socket, flow: :trains, journeys: journeys, journey_index: nil)}

      {:ok, []} ->
        {:noreply, assign_error(socket, l("No trains found between these stations at that time"))}

      _ ->
        {:noreply,
         assign_error(socket, l("Train times can't be reached right now. Please try again in a moment."))}
    end
  end

  def handle_event("find_trains", _params, socket),
    do: {:noreply, assign_error(socket, l("Pick two different stations first"))}

  def handle_event("pick_journey", %{"index" => index}, socket) do
    index = String.to_integer(index)

    if index >= 0 and index < length(socket.assigns.journeys),
      do: {:noreply, assign(socket, journey_index: index)},
      else: {:noreply, socket}
  end

  def handle_event("choose_visibility", params, socket) do
    visibility = if params["visibility"] == "circles", do: "circles", else: "only_me"
    known = MapSet.new(socket.assigns.circles, & &1.id)

    picked =
      (params["circles"] || [])
      |> List.wrap()
      |> Enum.filter(&MapSet.member?(known, &1))
      |> MapSet.new()

    {:noreply, assign(socket, visibility: visibility, picked_circles: picked)}
  end

  def handle_event("save", _params, %{assigns: %{journey_index: index}} = socket)
      when is_integer(index) do
    journey = Enum.at(socket.assigns.journeys, index)
    circles = MapSet.to_list(socket.assigns.picked_circles)

    case Trains.save_commute(current_user(socket), journey, socket.assigns.visibility, circles) do
      {:ok, _} ->
        {:noreply, socket |> reset_flow() |> load() |> assign_flash(:info, l("Your train is saved"))}

      {:error, message} when is_binary(message) ->
        {:noreply, assign_error(socket, message)}

      _ ->
        {:noreply, assign_error(socket, l("Your train could not be saved"))}
    end
  end

  def handle_event("save", _params, socket),
    do: {:noreply, assign_error(socket, l("Pick a train first"))}

  def handle_event("remove", %{"journey" => journey_id}, socket) do
    Trains.remove_commute(current_user(socket), journey_id)
    {:noreply, socket |> load() |> assign_flash(:info, l("Your train is removed"))}
  end

  # "Take this train too" (a friend's train) and "Same again next week" (one's own): open the steps with the stations, day and time filled in, so the person still picks and chooses who sees it
  def handle_event("prefill", %{"trip" => trip_id} = params, socket) do
    case Enum.find(all_visible_trips(socket), &(&1.id == trip_id)) do
      nil ->
        {:noreply, socket}

      trip ->
        days = if params["next_week"] == "true", do: 7, else: 0
        depart = DateTime.add(trip.departs_at, days * 86_400, :second)
        local = BrusselsTime.from_utc(depart)
        stations = IRail.stations()
        from = Enum.find(stations, &(&1.id == trip.from_station_id))
        to = Enum.find(stations, &(&1.id == trip.to_station_id))

        socket =
          socket
          |> reset_flow()
          |> assign(
            flow: :stations,
            day: NaiveDateTime.to_date(local),
            hour: max(local.hour, 5),
            from: from,
            to: to,
            from_query: (from && from.name) || "",
            to_query: (to && to.name) || ""
          )

        if from && to, do: handle_event("find_trains", %{}, socket), else: {:noreply, socket}
    end
  end

  defp all_visible_trips(socket), do: Enum.flat_map(socket.assigns.shared, & &1.legs)

  defp leave_after(%{day: day, hour: hour}) do
    # the Belgian clock time, as UTC (Belgium is 1 or 2 hours ahead)
    naive = NaiveDateTime.new!(day, Time.new!(hour, 0, 0))
    guess = DateTime.from_naive!(naive, "Etc/UTC")
    DateTime.add(guess, -BrusselsTime.offset_seconds(guess), :second)
  end

  # helpers for the template

  def days do
    today = BrusselsTime.today()
    for n <- 0..6, do: Date.add(today, n)
  end

  def day_label(date) do
    case Date.diff(date, BrusselsTime.today()) do
      0 -> l("Today")
      1 -> l("Tomorrow")
      _ -> weekday(date) <> " " <> to_string(date.day)
    end
  end

  defp weekday(date) do
    case Date.day_of_week(date) do
      1 -> l("Mon")
      2 -> l("Tue")
      3 -> l("Wed")
      4 -> l("Thu")
      5 -> l("Fri")
      6 -> l("Sat")
      7 -> l("Sun")
    end
  end

  def hours, do: @hours
  def hour_label(h), do: String.pad_leading(to_string(h), 2, "0") <> ":00"

  def clock(time), do: BrusselsTime.clock(time)
  def describe_live(live), do: GettingThereLive.describe_live(live)
  def person_name(trip), do: GettingThereLive.person_name(trip)
  def changes_label(n), do: GettingThereLive.changes_label(n)

  def shared_label("circles", circle_ids, circles) do
    names = for c <- circles, c.id in circle_ids, do: c.name
    l("Shared with %{circles}", circles: Enum.join(names, ", "))
  end

  def shared_label(_, _, _), do: l("Only you see this")

  @doc "Which friends shared a train of this journey, by name."
  def friends_on(journey, trains, viewer_id) do
    vehicles = MapSet.new(journey.legs, &{&1.vehicle_id, BrusselsTime.date(&1.departs_at)})

    trains
    |> Enum.filter(&MapSet.member?(vehicles, {&1.vehicle_id, &1.service_date}))
    |> Enum.flat_map(& &1.trips)
    |> Enum.reject(&(&1.user_id == viewer_id))
    |> Enum.map(&person_name/1)
    |> Enum.uniq()
  end

  def live_window?(trip), do: Status.live_window?(trip)

  def train_names(journey), do: GettingThereLive.train_names(journey)
  def nmbs_app_url, do: GettingThereLive.nmbs_app_url()
  def companions_label(companions), do: GettingThereLive.companions_label(companions)
  def journey_sentence(journey, viewer_id), do: GettingThereLive.journey_sentence(journey, viewer_id)
end
