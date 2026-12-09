defmodule Bonfire.Click.Trains.Sharing do
  @moduledoc """
  Who may see which train pick, and how picks are grouped by train. Plain functions with no database, so the privacy rules are easy to read and to test.

  The rules (also in the "I'm taking this train" design doc):

  - A pick marked `"only_me"` (the default) is seen by the person who made it, and nobody else.
  - A pick marked `"going"` is also seen by people who said "I'm in" to the plan, and by its host, as long as the person who made it is still going (or is the host).
  - People who are not going themselves (and are not the host) see no one else's picks.
  - A commute (a train with no plan) marked `"circles"` is seen by the people in the circles its owner picked, while they are in them, and nobody else.
  """

  @plan_visibilities ["only_me", "going"]
  @commute_visibilities ["only_me", "circles"]

  @doc "The choices a person has for who sees their train to a plan (`:plan`) or their commute (`:commute`), narrowest first. The first is the default."
  def visibilities(kind \\ :plan)
  def visibilities(:plan), do: @plan_visibilities
  def visibilities(:commute), do: @commute_visibilities

  def default_visibility, do: "only_me"

  @doc """
  Whether the viewer may see the pick.

  `context` holds what is known about the plan: `:viewer_id`, `:host_id`, and `:going_ids` (a `MapSet` of the people who said "I'm in").
  """
  def visible?(%{user_id: owner} = _trip, %{viewer_id: owner}) when not is_nil(owner), do: true

  def visible?(%{visibility: "going", user_id: owner} = trip, %{viewer_id: viewer} = context)
      when not is_nil(viewer) do
    Map.get(trip, :event_id, :plan) != nil and in_the_plan?(viewer, context) and
      in_the_plan?(owner, context)
  end

  # `context.member_of`: a `MapSet` of the circles the viewer is in
  def visible?(%{visibility: "circles", circle_ids: [_ | _] = circles, event_id: nil}, %{
        viewer_id: viewer,
        member_of: %MapSet{} = member_of
      })
      when not is_nil(viewer) do
    Enum.any?(circles, &MapSet.member?(member_of, &1))
  end

  def visible?(_trip, _context), do: false

  @doc "Only the picks the viewer may see."
  def visible(trips, context), do: Enum.filter(trips, &visible?(&1, context))

  @doc """
  Groups picks by train (the same train on the same day), soonest first. Each group is `%{vehicle_id, vehicle_name, service_date, departs_at, trips}`, with the viewer's own pick first in `trips`, then by where people get on, in the order the train reaches them.
  """
  def by_train(trips, viewer_id \\ nil) do
    trips
    |> Enum.group_by(&{&1.vehicle_id, &1.service_date})
    |> Enum.map(fn {{vehicle_id, date}, group} ->
      sorted =
        Enum.sort_by(group, fn t ->
          {if(t.user_id == viewer_id, do: 0, else: 1), DateTime.to_unix(t.departs_at)}
        end)

      %{
        vehicle_id: vehicle_id,
        vehicle_name: hd(group).vehicle_name,
        service_date: date,
        departs_at: group |> Enum.map(& &1.departs_at) |> Enum.min(DateTime),
        trips: sorted
      }
    end)
    |> Enum.sort_by(&DateTime.to_unix(&1.departs_at))
  end

  defp in_the_plan?(nil, _context), do: false
  defp in_the_plan?(id, %{host_id: id}), do: true
  defp in_the_plan?(id, %{going_ids: %MapSet{} = going}), do: MapSet.member?(going, id)
  defp in_the_plan?(_id, _context), do: false
end
