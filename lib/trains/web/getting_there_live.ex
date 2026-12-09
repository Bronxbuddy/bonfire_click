defmodule Bonfire.Click.Trains.Web.GettingThereLive do
  @moduledoc """
  The "Getting there" page of a plan (`/plans/:id/getting-there`): the trains guests take to it, and, for a guest who said "I'm in", a short flow to add theirs (from, to, pick a train, who sees it).

  Who sees which train is decided by `Bonfire.Click.Trains`; this page only shows what it is given.
  """
  use Bonfire.UI.Common.Web, :surface_live_view

  import Bonfire.Common.Config, only: [repo: 0]

  alias Bonfire.Click.Trains
  alias Bonfire.Click.Trains.BrusselsTime
  alias Bonfire.Click.Trains.IRail
  alias Bonfire.Click.Trains.Sharing
  alias Bonfire.Click.Trains.StationSearch
  alias Bonfire.Click.Trains.Status

  on_mount {LivePlugs, [Bonfire.UI.Me.LivePlugs.LoadCurrentUser]}

  def mount(%{"id" => event_id}, _session, socket) do
    user = current_user(socket)

    with true <- Trains.enabled?(),
         {:ok, event} <- Bonfire.Gatherings.Events.read(event_id, current_user: user) do
      event = repo().maybe_preload(event, [:post_content, :time_span, :created])

      {:ok,
       socket
       |> assign(
         page: "events",
         page_title: l("Getting there"),
         back: true,
         no_index: true,
         event: event,
         event_name: e(event, :post_content, :name, nil) || l("this plan"),
         event_path: Bonfire.Common.URIs.path(event),
         starts_at: starts_at(event)
       )
       |> reset_flow()
       |> load()}
    else
      _ ->
        {:ok,
         socket
         |> assign_error(l("This plan could not be found, or trains are not turned on here"))
         |> redirect_to("/events")}
    end
  end

  # the flow to add a train: :closed, then :stations, then :trains
  defp reset_flow(socket) do
    assign(socket,
      flow: :closed,
      from: nil,
      to: nil,
      from_query: "",
      to_query: "",
      suggestions: %{"from" => [], "to" => []},
      journeys: [],
      journey_index: nil,
      visibility: Sharing.default_visibility(),
      searching: false
    )
  end

  defp load(socket) do
    user = current_user(socket)
    %{mine: mine, journeys: shared, in_the_plan?: in_plan} =
      Trains.for_plan(user, socket.assigns.event)

    assign(socket,
      mine: mine,
      mine_visibility: (List.first(mine) || %{visibility: nil}).visibility,
      shared: Trains.with_journey_live(shared),
      viewer_id: id(user),
      in_the_plan: in_plan
    )
  end

  def handle_event("open_flow", _params, socket),
    do: {:noreply, assign(socket, flow: :stations)}

  def handle_event("close_flow", _params, socket), do: {:noreply, reset_flow(socket)}

  # typing in the From or To box: suggests stations from the list Click holds
  def handle_event("search_station", %{"_target" => [field | _]} = params, socket)
      when field in ["from", "to"] do
    query = params[field] || ""

    {:noreply,
     assign(socket,
       suggestions: Map.put(socket.assigns.suggestions, field, StationSearch.search(IRail.stations(), query)),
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
           journey_index: nil
         )}
    end
  end

  def handle_event("find_trains", _params, %{assigns: %{from: %{id: from}, to: %{id: to}}} = socket)
      when from != to do
    arrive_by = socket.assigns.starts_at || DateTime.add(DateTime.utc_now(), 2 * 60 * 60, :second)

    case IRail.connections(from, to, arrive_by) do
      {:ok, [_ | _] = journeys} ->
        {:noreply, assign(socket, flow: :trains, journeys: journeys, journey_index: nil)}

      {:ok, []} ->
        {:noreply, assign_error(socket, l("No trains found between these stations before the plan starts"))}

      _ ->
        {:noreply, assign_error(socket, l("Train times can't be reached right now. Please try again in a moment."))}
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

  def handle_event("choose_visibility", %{"visibility" => visibility}, socket) do
    if visibility in Sharing.visibilities(),
      do: {:noreply, assign(socket, visibility: visibility)},
      else: {:noreply, socket}
  end

  # the journey is taken from what this page was given by iRail, by its place in the list, never from the browser
  def handle_event("save", _params, %{assigns: %{journey_index: index}} = socket)
      when is_integer(index) do
    journey = Enum.at(socket.assigns.journeys, index)

    case Trains.save(current_user(socket), socket.assigns.event, journey, socket.assigns.visibility) do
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

  def handle_event("set_visibility", %{"visibility" => visibility}, socket) do
    case Trains.set_visibility(current_user(socket), socket.assigns.event, visibility) do
      {:ok, _} -> {:noreply, load(socket)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("remove", _params, socket) do
    Trains.clear(current_user(socket), socket.assigns.event)
    {:noreply, socket |> load() |> assign_flash(:info, l("Your train is removed"))}
  end

  # helpers for the template

  def clock(time), do: BrusselsTime.clock(time)

  @doc "The live state as `{tone, text}` pairs, in the person's language."
  def describe_live(live) do
    for {tone, what, b} <- Status.describe(live) do
      {tone,
       case what do
         :cancelled -> l("Cancelled")
         :on_time -> l("On time")
         :late -> l("+%{minutes} min", minutes: b[:minutes])
         :platform -> l("Platform %{platform}", platform: b[:platform])
         :platform_changed -> l("Platform changed to %{platform}", platform: b[:platform])
         :left -> l("On its way")
         :arrived -> l("Arrived")
       end}
    end
  end

  def person_name(trip),
    do: e(trip, :user, :profile, :name, nil) || e(trip, :user, :character, :username, nil) || l("Someone")

  def visibility_label("going"), do: l("Guests who are going")
  def visibility_label(_), do: l("Only me")

  def visibility_hint("going"),
    do: l("People who said \"I'm in\" to this plan, and its host. Nobody else.")

  def visibility_hint(_), do: l("Nobody else sees it. A reminder for you, with live delays.")

  def changes_label(0), do: l("Direct")
  def changes_label(1), do: l("1 change")
  def changes_label(n), do: l("%{count} changes", count: n)

  def visibilities, do: Sharing.visibilities(:plan)

  def train_names(journey), do: Sharing.train_names(journey)
  def nmbs_app_url, do: Trains.nmbs_app_url()

  def companions_label([]), do: nil

  def companions_label(companions) do
    names = companions |> Enum.map(&person_name/1) |> Enum.uniq() |> Enum.join(", ")
    l("Same train as %{names}", names: names)
  end

  @doc "On a plan everyone goes to the same place, so the card says where each person comes from."
  def plan_sentence(journey, viewer_id) do
    if journey.user_id == viewer_id,
      do: l("You come from %{from}", from: journey.from_station_name),
      else: l("%{name} comes from %{from}", name: person_name(journey), from: journey.from_station_name)
  end

  def journey_sentence(journey, viewer_id) do
    if journey.user_id == viewer_id,
      do: l("You go from %{from} to %{to}", from: journey.from_station_name, to: journey.to_station_name),
      else:
        l("%{name} goes from %{from} to %{to}",
          name: person_name(journey),
          from: journey.from_station_name,
          to: journey.to_station_name
        )
  end

  defp starts_at(event) do
    case e(event, :time_span, :has_beginning, nil) do
      %DateTime{} = dt -> dt
      %NaiveDateTime{} = ndt -> DateTime.from_naive!(ndt, "Etc/UTC")
      _ -> nil
    end
  end
end
