defmodule Bonfire.Click.Trains do
  @moduledoc """
  "I'm taking this train": people share the Belgian train they take, see who else is on it, and its live delays.

  To a plan: a guest who said "I'm in" shares their train with the other guests.
  - `save/4` stores a person's journey to a plan (one row per train, `Bonfire.Click.Trains.Trip`), in place of any earlier one.
  - `for_plan/2` gives what a viewer may see: their own journey, and the trains others shared with the plan's guests, grouped by train.

  Commutes, with no plan: "I'm taking the train home on Friday", shared with some of the person's circles, so friends going the same way can take the same one.
  - `save_commute/4`, `remove_commute/2` and `commutes/1` (the viewer's own, and those friends shared with them, from today on).

  `with_live_status/2` adds iRail's live state to trains that leave soon.

  Who sees what is decided by `Bonfire.Click.Trains.Sharing`. Off until the instance's admin turns it on (`enabled?/0`).
  """
  use Bonfire.Common.Utils
  use Bonfire.Common.Repo
  import Ecto.Query
  import Untangle

  alias Bonfire.Click.Trains.BrusselsTime
  alias Bonfire.Click.Trains.IRail
  alias Bonfire.Click.Trains.Sharing
  alias Bonfire.Click.Trains.Status
  alias Bonfire.Click.Trains.Trip
  alias Bonfire.Data.Edges.Edge

  @doc "Whether the feature is on for this instance. Off by default; the admin turns it on in the instance settings."
  def enabled? do
    Bonfire.Common.Config.get([Bonfire.Click.Trains, :enabled], false) == true
  end

  @doc """
  Saves the person's journey to the plan: the legs of one journey from `IRail.connections/3`, seen by `visibility` (`"only_me"` or `"going"`). Replaces any journey they saved for this plan before.

  Only someone who said "I'm in" to the plan, or its host, may save one.
  """
  def save(%{} = user, %{} = event, %{legs: [_ | _] = legs}, visibility) do
    cond do
      not enabled?() ->
        error(l("Sharing trains is not turned on here"))

      not in_the_plan?(user, event) ->
        error(l("Say \"I'm in\" to the plan first, then add your train"))

      true ->
        delete_expired()

        repo().transact_with(fn ->
          clear(user, event)
          insert_journey(user, legs, event_id: id(event), visibility: visibility)
        end)
    end
  end

  def save(_user, _event, _journey, _visibility), do: error(l("Pick a train first"))

  @doc "Changes who sees the person's journey to the plan."
  def set_visibility(%{} = user, %{} = event, visibility) do
    if visibility in Sharing.visibilities(:plan) do
      {count, _} =
        from(t in Trip, where: t.user_id == ^id(user) and t.event_id == ^id(event))
        |> repo().update_all(set: [visibility: visibility])

      {:ok, count}
    else
      error(l("Unknown choice"))
    end
  end

  @doc "Removes the person's journey to the plan."
  def clear(%{} = user, %{} = event) do
    from(t in Trip, where: t.user_id == ^id(user) and t.event_id == ^id(event))
    |> repo().delete_all()

    :ok
  end

  @doc """
  What the viewer may see on the plan, as `%{mine: [trip], trains: [group]}`: their own journey (in order of its legs), and every train with at least one pick they may see (`Sharing.by_train/2`), with each person's profile loaded.
  """
  def for_plan(viewer, %{} = event) do
    delete_expired()

    trips =
      from(t in Trip, where: t.event_id == ^id(event), order_by: [asc: t.departs_at])
      |> repo().all()

    context = %{
      viewer_id: id(viewer),
      host_id: host_id(event),
      going_ids: going_ids(event, trips |> Enum.map(& &1.user_id) |> Enum.concat([id(viewer)]))
    }

    in_the_plan? =
      context.viewer_id == context.host_id or MapSet.member?(context.going_ids, context.viewer_id)

    # someone who is no longer going has no train to the plan: their pick goes (others already stopped seeing it, see `Sharing`)
    trips =
      if not in_the_plan? and Enum.any?(trips, &(&1.user_id == id(viewer))) do
        clear(viewer, event)
        Enum.reject(trips, &(&1.user_id == id(viewer)))
      else
        trips
      end

    visible =
      trips
      |> Sharing.visible(context)
      |> repo().preload(user: [:profile, :character])

    %{
      mine: visible |> Enum.filter(&(&1.user_id == id(viewer))) |> Enum.sort_by(& &1.leg),
      trains: Sharing.by_train(visible, id(viewer)),
      journeys: Sharing.by_journey(visible, id(viewer)),
      in_the_plan?: in_the_plan?
    }
  end

  @doc """
  Adds `:live` (iRail's live state, or nil) to each train group that leaves soon, read at the viewer's own stop when they are on it, else at the first person's. Trains outside the live window are not asked about.
  """
  def with_live_status(groups, viewer_id \\ nil) do
    window = Bonfire.Common.Config.get([Bonfire.Click.Trains, :live_window_before], 3 * 60 * 60 * 1000)

    Enum.map(groups, fn group ->
      trip = Enum.find(group.trips, &(&1.user_id == viewer_id)) || hd(group.trips)

      live =
        if Status.live_window?(trip, DateTime.utc_now(), window) do
          IRail.vehicle_status(
            group.vehicle_id,
            group.service_date,
            trip.from_station_id,
            trip.to_station_id
          )
        end

      Map.put(group, :live, live)
    end)
  end

  @doc """
  Saves a commute (a journey from `IRail.connections/4` with no plan), seen by `visibility`: `"only_me"`, or `"circles"` with `circle_ids`, which must be circles the person made (others are left out; none left means only them).
  """
  def save_commute(user, journey, visibility, circle_ids \\ [])

  def save_commute(%{} = user, %{legs: [_ | _] = legs}, visibility, circle_ids) do
    if enabled?() do
      delete_expired()
      circle_ids = own_circle_ids(user, circle_ids)

      {visibility, circle_ids} =
        case {visibility, circle_ids} do
          {"circles", [_ | _]} -> {"circles", circle_ids}
          _ -> {"only_me", []}
        end

      repo().transact_with(fn ->
        insert_journey(user, legs, visibility: visibility, circle_ids: circle_ids)
      end)
    else
      error(l("Sharing trains is not turned on here"))
    end
  end

  def save_commute(_user, _journey, _visibility, _circle_ids), do: error(l("Pick a train first"))

  @doc "Removes one of the person's commutes (all its trains)."
  def remove_commute(%{} = user, journey_id) do
    from(t in Trip,
      where: t.user_id == ^id(user) and t.journey_id == ^journey_id and is_nil(t.event_id)
    )
    |> repo().delete_all()

    :ok
  end

  @doc """
  The viewer's commutes and those shared with them, from today on, as `%{mine: [journey], trains: [group]}`: `mine` is the viewer's own, one entry per journey (`%{journey_id, visibility, circle_ids, legs}`), soonest first; `trains` groups every visible train by train and day (`Sharing.by_train/2`), the viewer's own included.
  """
  def commutes(%{} = viewer) do
    delete_expired()
    viewer_id = id(viewer)
    member_of = member_of(viewer_id)
    member_list = MapSet.to_list(member_of)

    trips =
      from(t in Trip,
        where:
          is_nil(t.event_id) and t.service_date >= ^BrusselsTime.today() and
            (t.user_id == ^viewer_id or
               (t.visibility == "circles" and
                  fragment("? && ?::uuid[]", t.circle_ids, type(^member_list, {:array, Needle.UID})))),
        order_by: [asc: t.departs_at]
      )
      |> repo().all()
      |> Sharing.visible(%{viewer_id: viewer_id, member_of: member_of})
      |> repo().preload(user: [:profile, :character])

    mine =
      trips
      |> Enum.filter(&(&1.user_id == viewer_id))
      |> Enum.group_by(& &1.journey_id)
      |> Enum.map(fn {journey_id, legs} ->
        legs = Enum.sort_by(legs, & &1.leg)

        %{
          journey_id: journey_id,
          visibility: hd(legs).visibility,
          circle_ids: hd(legs).circle_ids,
          legs: legs
        }
      end)
      |> Enum.sort_by(&DateTime.to_unix(hd(&1.legs).departs_at))

    %{
      mine: mine,
      trains: Sharing.by_train(trips, viewer_id),
      journeys: Sharing.by_journey(trips, viewer_id)
    }
  end

  def commutes(_), do: %{mine: [], trains: [], journeys: []}

  @doc "The circles the person made, to pick from, as `[%{id, name}]`."
  def my_circles(%{} = user) do
    Bonfire.Boundaries.Circles.list_my(user)
    |> Enum.map(&%{id: id(&1), name: Bonfire.Boundaries.Circles.circle_name(&1) || l("Circle")})
  rescue
    e ->
      error(e, "Could not list circles")
      []
  end

  def my_circles(_), do: []

  @doc """
  Adds `:live` to each journey (`Sharing.by_journey/2`) that leaves soon: iRail's live state of its first train where the person gets on, since that is when they leave. Others are not asked about.
  """
  def with_journey_live(journeys) do
    window = Bonfire.Common.Config.get([Bonfire.Click.Trains, :live_window_before], 3 * 60 * 60 * 1000)

    Enum.map(journeys, fn %{legs: [leg | _]} = journey ->
      live =
        if Status.live_window?(leg, DateTime.utc_now(), window) do
          IRail.vehicle_status(leg.vehicle_id, leg.service_date, leg.from_station_id, leg.to_station_id)
        end

      Map.put(journey, :live, live)
    end)
  end

  @doc "Where \"Open the NMBS app\" goes: NMBS's own link, which opens their app, or its download page."
  def nmbs_app_url, do: "https://www.belgiantrain.be/app"

  @doc "Deletes picks for trains more than `keep_days` (2) days old. Run at most once an hour, when the feature is used, so no scheduled job is needed."
  def delete_expired do
    key = "bonfire_click:trains:delete_expired"

    case Bonfire.Common.Cache.get(key) do
      {:ok, true} ->
        :ok

      _ ->
        Bonfire.Common.Cache.put(key, true, expire: 60 * 60 * 1000)
        keep = Bonfire.Common.Config.get([Bonfire.Click.Trains, :keep_days], 2)
        cutoff = Date.add(BrusselsTime.today(), -keep)

        {count, _} =
          from(t in Trip, where: t.service_date < ^cutoff)
          |> repo().delete_all()

        if count > 0, do: debug(count, "Deleted old train picks")
        :ok
    end
  end

  @doc "Whether the person said \"I'm in\" to the plan, or hosts it."
  def in_the_plan?(%{} = user, %{} = event) do
    id(user) == host_id(event) or MapSet.member?(going_ids(event, [id(user)]), id(user))
  end

  def in_the_plan?(_, _), do: false

  defp host_id(event) do
    event
    |> repo().maybe_preload(:created)
    |> e(:created, :creator_id, nil)
  end

  # which of these people said "I'm in" (an RSVP "going" edge to the event), in one query
  defp going_ids(event, user_ids) do
    user_ids = user_ids |> Enum.reject(&is_nil/1) |> Enum.uniq()

    if user_ids == [] do
      MapSet.new()
    else
      going_table = Bonfire.Gatherings.RSVP.Going.__pointers__(:table_id)

      from(e in Edge,
        where:
          e.object_id == ^id(event) and e.subject_id in ^user_ids and e.table_id == ^going_table,
        select: e.subject_id
      )
      |> repo().all()
      |> MapSet.new()
    end
  end

  defp insert_journey(user, legs, attrs) do
    journey_id = Needle.UID.generate(Trip)

    legs
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {leg, index}, {:ok, acc} ->
      row =
        leg
        |> Map.take([
          :vehicle_id,
          :vehicle_name,
          :from_station_id,
          :from_station_name,
          :to_station_id,
          :to_station_name,
          :departs_at,
          :arrives_at
        ])
        |> Map.merge(%{
          user_id: id(user),
          journey_id: journey_id,
          leg: index,
          service_date: BrusselsTime.date(leg.departs_at)
        })
        |> Map.merge(Map.new(attrs))

      case repo().insert(Trip.changeset(row)) do
        {:ok, trip} -> {:cont, {:ok, [trip | acc]}}
        {:error, _} = e -> {:halt, e}
      end
    end)
    |> case do
      {:ok, trips} -> {:ok, Enum.reverse(trips)}
      error -> error
    end
  end

  # the circles the viewer is in (whoever made them)
  defp member_of(nil), do: MapSet.new()

  defp member_of(viewer_id) do
    from(e in Bonfire.Data.AccessControl.Encircle,
      where: e.subject_id == ^viewer_id,
      select: e.circle_id
    )
    |> repo().all()
    |> MapSet.new()
  end

  # only circles the person made themselves
  defp own_circle_ids(_user, []), do: []

  defp own_circle_ids(user, circle_ids) when is_list(circle_ids) do
    mine = user |> my_circles() |> MapSet.new(& &1.id)
    circle_ids |> Enum.uniq() |> Enum.filter(&MapSet.member?(mine, &1))
  end

  defp own_circle_ids(_user, _), do: []
end
