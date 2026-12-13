defmodule Bonfire.Click.API do
  @moduledoc """
  What the Click app needs from the server, on top of Bonfire: hangouts and events (native `Bonfire.Gatherings` events) with answers and invitations, the person's rings and cliques (circles), and posts to an audience. The JSON shapes are in `Bonfire.Click.API.JSON`; the routes in `Bonfire.Click.Web.Routes`.

  Privacy rules, the same as the app's:

  - Who sees an event or post is exactly the audience the person picked (`Bonfire.Click.API.Audience`).
  - Answers are never put in a feed. A guest list is shown to the people who can see a non-public event (they were picked together), and to the host; on a public event others see only how many are going.
  - Rings are private circles only their owner sees.
  """
  use Bonfire.Common.Utils
  use Bonfire.Common.Repo
  import Ecto.Query

  alias Bonfire.Click.API.Audience
  alias Bonfire.Data.Edges.Edge
  alias Bonfire.Gatherings.Events
  alias Bonfire.Gatherings.RSVPs
  alias Bonfire.Boundaries.Circles

  # the stereotype circles Bonfire keeps for each person (slugs from `:bonfire_boundaries` circles config)
  @followers :followers
  @following :followed
  # the names of the rings' circles; Friends is the outer ring and includes Closest
  @ring_names %{"closest" => "Closest", "friends" => "Friends"}
  @ring_circle_names Map.values(@ring_names)

  @answers %{"going" => :going, "maybe" => :interested, "cant" => :not_going}

  @doc "What this server can do, so the app hides what it can't."
  def features do
    ["events", "cliques", "rings", "posting", "bring_lists"]
  end

  ## People, rings, cliques

  @doc "Ring id => circle id, creating the person's ring circles the first time (empty, private: nobody is added or told)."
  def ring_circle_ids(user) do
    Map.new(@ring_names, fn {ring, name} ->
      {:ok, circle} = Circles.get_or_create(name, user)
      {ring, id(circle)}
    end)
  end

  @doc "The person's four rings, each with its people: Closest, Friends (includes Closest), Clicked (they follow each other) and Followers (follow them, not clicked)."
  def rings(user) do
    ids = ring_circle_ids(user)
    closest = member_ids(ids["closest"])
    friends = Enum.uniq(member_ids(ids["friends"]) ++ closest)
    followers = stereotype_member_ids(user, @followers)
    following = MapSet.new(stereotype_member_ids(user, @following))
    clicked = Enum.filter(followers, &MapSet.member?(following, &1))

    [
      %{id: "closest", name: "Closest", note: l("The few you would call at 3 am"), personIds: closest},
      %{id: "friends", name: "Friends", note: l("People you clicked with and see often"), personIds: friends},
      %{id: "clicked", name: "Clicked", note: l("Everyone you clicked with"), personIds: clicked},
      %{
        id: "followers",
        name: "Followers",
        note: l("They follow you; you did not click"),
        personIds: Enum.reject(followers, &MapSet.member?(following, &1))
      }
    ]
  end

  @doc "The person's own circles that are cliques: not built-in, not a stereotype, not a ring."
  def cliques(user) do
    circles =
      Circles.list_my(user, exclude_stereotypes: true, exclude_built_ins: true)
      |> repo().maybe_preload([:named, :extra_info])
      |> Enum.reject(&(circle_name(&1) in @ring_circle_names))

    members = members_by_circle(Enum.map(circles, &id/1))

    for c <- circles do
      %{
        id: id(c),
        name: circle_name(c),
        kind: e(c, :extra_info, :info, "click_kind", nil) || "crew",
        summary: e(c, :extra_info, :summary, nil),
        personIds: Map.get(members, id(c), [])
      }
    end
  end

  @clique_kinds ~w(crew community organisation family neighbourhood)

  def create_clique(user, name, kind, person_ids) when is_binary(name) do
    name = String.trim(name)
    kind = if kind in @clique_kinds, do: kind, else: "crew"

    cond do
      name == "" ->
        {:error, l("Give the clique a name.")}

      name in @ring_circle_names ->
        {:error, l("That name is taken by one of your rings. Pick another.")}

      true ->
        with {:ok, circle} <-
               Circles.create(user, %{named: %{name: name}, extra_info: %{info: %{"click_kind" => kind}}}) do
          ids = List.wrap(person_ids) |> Enum.filter(&is_binary/1)
          if ids != [], do: Circles.add_to_circles(ids, circle)
          {:ok, %{id: id(circle), name: name, kind: kind, personIds: ids}}
        end
    end
  end

  def create_clique(_, _, _, _), do: {:error, l("Give the clique a name.")}

  def delete_clique(user, id) do
    with {:ok, circle} <- Circles.get_for_caretaker(id, user) do
      if circle_name(circle) in @ring_circle_names,
        do: {:error, l("Rings can't be removed.")},
        else: Circles.delete(circle, current_user: user)
    end
  end

  @doc "Everyone the person may want to pick: their rings and the people in their cliques."
  def people(user) do
    ids =
      (Enum.flat_map(rings(user), & &1.personIds) ++ Enum.flat_map(cliques(user), & &1.personIds))
      |> Enum.uniq()

    load_people(ids)
  end

  def load_people([]), do: []

  def load_people(ids) do
    from(u in Bonfire.Data.Identity.User, where: u.id in ^ids)
    |> repo().all()
    |> repo().maybe_preload([:profile, character: [:peered]])
  end

  ## Gatherings

  @doc "Upcoming events for the app's This week: those of the people the person follows and their own, and every event they were invited to or answered, soonest first."
  def upcoming(user) do
    mine_or_followed = Events.list_by_feed(:upcoming, %{}, current_user: user, feed_name: :my, limit: 60)

    related_ids = related_event_ids(user)

    related =
      if related_ids == [],
        do: %{edges: []},
        else: Events.list_by_feed(:upcoming, %{}, current_user: user, ids: related_ids, limit: 60)

    (e(mine_or_followed, :edges, []) ++ e(related, :edges, []))
    |> Enum.uniq_by(&id/1)
    |> Enum.take(80)
    |> prepare(user)
  end

  @doc "One event, if the person may see it."
  def gathering(user, id) do
    with {:ok, event} <- Events.read(id, current_user: user) do
      {:ok, event |> List.wrap() |> prepare(user) |> List.first()}
    end
  end

  @doc """
  Makes a hangout or an event. `params` is what the app sends: `kind`, `title`, `description`, `start`, `end` (ISO 8601), `place`, `audience`, `bring` (a list of labels). The audience decides the boundary (`Bonfire.Click.API.Audience`); with a clique or picked people, each of them is also invited, so they show in the guest list and are told.
  """
  def create(user, params) do
    with :ok <- creation_enabled(),
         {:ok, audience} <- Audience.cast(params["audience"], my_clique_ids(user)),
         :ok <- not_a_plan(params),
         {:ok, attrs} <- event_attrs(params, audience) do
      opts = Audience.boundary_opts(audience, ring_ids_if_needed(user, audience))

      with {:ok, event} <-
             Events.create(
               current_user: user,
               event_attrs: attrs,
               boundary: opts[:boundary],
               to_circles: opts[:to_circles],
               membership: opts[:membership]
             ) do
        invite_audience(user, event, audience)
        gathering(user, id(event))
      end
    end
  end

  # the admin's "Event publishing" switch (Settings > Instance), the same one Bonfire's own event composer obeys
  defp creation_enabled do
    if Bonfire.Gatherings.Web.NewEventButtonLive.local_creation?(),
      do: :ok,
      else: {:error, l("Making events is switched off on this server. Its admin can switch on \"Event publishing\" in the instance settings.")}
  end

  defp not_a_plan(%{"kind" => "plan"}),
    do: {:error, l("This server can't make plans with a time picker yet. Pick a time and make a hangout.")}

  defp not_a_plan(_), do: :ok

  defp event_attrs(params, audience) do
    name = params["title"] |> to_string() |> String.trim()
    starts = parse_time(params["start"])
    ends = parse_time(params["end"])

    cond do
      name == "" ->
        {:error, l("Give it a name, so people know what it is.")}

      is_nil(starts) ->
        {:error, l("Pick when it starts.")}

      ends && DateTime.compare(ends, starts) == :lt ->
        {:error, l("It can't end before it starts.")}

      true ->
        bring =
          params["bring"]
          |> List.wrap()
          |> Enum.filter(&is_binary/1)
          |> Enum.map(&String.trim/1)
          |> Enum.reject(&(&1 == ""))
          |> Enum.take(30)
          |> Enum.with_index()
          |> Enum.map(fn {label, i} -> %{"id" => "b#{i}", "label" => String.slice(label, 0, 80)} end)

        {:ok,
         %{
           post_content: %{
             name: name,
             html_body: params["description"] |> to_string() |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
           },
           time_span: %{has_beginning: starts, has_end: ends},
           place: blank_to_nil(params["place"]),
           extra_info: %{
             info: %{
               "click_kind" => if(params["kind"] == "event", do: "event", else: "hangout"),
               "click_audience" => audience,
               "click_bring" => bring
             }
           }
         }}
    end
  end

  defp invite_audience(user, event, %{"kind" => "invite", "personIds" => ids}), do: invite_all(user, event, ids)

  defp invite_audience(user, event, %{"kind" => "clique", "cliqueId" => circle_id}),
    do: invite_all(user, event, member_ids(circle_id))

  # rings and public events are seen, not sent: nobody is notified of them
  defp invite_audience(_user, _event, _audience), do: :ok

  defp invite_all(user, event, ids) do
    for person <- load_people(Enum.reject(ids, &(&1 == id(user)))) do
      case RSVPs.invite(user, person, event) do
        {:ok, _} -> :ok
        other -> Untangle.warn(other, "Could not invite someone to a Click gathering")
      end
    end

    :ok
  end

  @doc "Answers an event (`going`, `maybe`, `cant`), or takes the answer back with `nil`."
  def answer(user, id, nil) do
    with {:ok, event} <- Events.read(id, current_user: user) do
      RSVPs.remove(user, event)
      gathering(user, id)
    end
  end

  def answer(user, id, answer) do
    with {:ok, rsvp} <- Map.fetch(@answers, answer) |> ok_or(l("That answer isn't one Click knows.")),
         {:ok, event} <- Events.read(id, current_user: user),
         {:ok, _} <- RSVPs.answer(user, event, rsvp) do
      gathering(user, id)
    end
  end

  @doc "Claims (`mine: true`) or lets go of a thing to bring. Anyone who can see the event may; only a claim of their own can be let go."
  def claim(user, id, item_id, mine) do
    with {:ok, event} <- Events.read(id, current_user: user),
         event = repo().maybe_preload(event, :extra_info),
         %{} = extra <- e(event, :extra_info, nil) || {:error, l("This one has nothing to bring.")} do
      info = extra.info || %{}

      bring =
        for item <- info["click_bring"] || [] do
          cond do
            item["id"] != item_id -> item
            mine and is_nil(item["person_id"]) -> Map.put(item, "person_id", id(user))
            not mine and item["person_id"] == id(user) -> Map.delete(item, "person_id")
            true -> item
          end
        end

      # the claim is stored on the event itself; its boundary was checked by reading it above
      with {:ok, _} <-
             extra
             |> Ecto.Changeset.change(info: Map.put(info, "click_bring", bring))
             |> repo().update() do
        gathering(user, id)
      end
    end
  end

  ## Posts

  @doc "Posts to the audience the person picked, and nothing wider."
  def post(user, text, audience) do
    text = text |> to_string() |> String.trim()

    with true <- text != "" || {:error, l("Write something first.")},
         {:ok, audience} <- Audience.cast(audience, my_clique_ids(user)) do
      opts = Audience.boundary_opts(audience, ring_ids_if_needed(user, audience))

      Bonfire.Posts.publish(
        current_user: user,
        post_attrs: %{post_content: %{html_body: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()}},
        boundary: opts[:boundary],
        to_circles: opts[:to_circles]
      )
      |> case do
        {:ok, post} ->
          {:ok,
           %{
             id: id(post),
             authorId: id(user),
             text: text,
             at: DateTime.utc_now() |> DateTime.to_iso8601(),
             audienceLabel: Audience.label(audience, Map.new(cliques(user), &{&1.id, &1.name}))
           }}

        other ->
          other
      end
    end
  end

  ## Helpers

  # loads what the JSON needs for a list of events, in a few queries
  defp prepare([], _user), do: []

  defp prepare(events, user) do
    events =
      repo().maybe_preload(events, [
        :post_content,
        :time_span,
        :extra_info,
        :created,
        primary_geolocation: [:geolocation]
      ])

    ids = Enum.map(events, &id/1)
    edges = guest_edges(ids)

    Enum.map(events, fn event ->
      %{
        event: event,
        guests: visible_guests(event, Map.get(edges, id(event), []), user),
        counts: RSVPs.counts(event)
      }
    end)
  end

  # every answer and invitation to these events, read without a boundary check: `visible_guests/3` decides who sees them
  defp guest_edges(event_ids) do
    table_ids = Enum.map(RSVPs.possible_answers(), & &1.__pointers__(:table_id))
    names = Map.new(RSVPs.possible_answers(), &{&1.__pointers__(:table_id), answer_name(&1)})

    from(e in Edge,
      where: e.object_id in ^event_ids and e.table_id in ^table_ids,
      select: {e.object_id, e.subject_id, e.table_id}
    )
    |> repo().all()
    |> Enum.group_by(&elem(&1, 0), fn {_, subject, table} -> %{personId: subject, answer: names[table]} end)
  end

  defp answer_name(Bonfire.Gatherings.RSVP.Going), do: "going"
  defp answer_name(Bonfire.Gatherings.RSVP.Interested), do: "maybe"
  defp answer_name(Bonfire.Gatherings.RSVP.NotGoing), do: "cant"
  defp answer_name(_invited), do: "invited"

  # the host sees everyone; on a non-public event everyone who can see it does (they were picked together); on a public one, a person sees only their own answer
  defp visible_guests(event, guests, user) do
    host = e(event, :created, :creator_id, nil)
    audience = e(event, :extra_info, :info, "click_audience", nil)

    guests =
      if host && not Enum.any?(guests, &(&1.personId == host)),
        do: [%{personId: host, answer: "going"} | guests],
        else: guests

    cond do
      id(user) == host -> guests
      is_map(audience) and audience["kind"] != "public" -> guests
      true -> Enum.filter(guests, &(&1.personId == id(user)))
    end
  end

  defp related_event_ids(user) do
    table_ids = Enum.map(RSVPs.possible_answers(), & &1.__pointers__(:table_id))

    from(e in Edge, where: e.subject_id == ^id(user) and e.table_id in ^table_ids, select: e.object_id, limit: 200)
    |> repo().all()
  end

  defp my_clique_ids(user), do: cliques(user) |> Enum.map(& &1.id) |> MapSet.new()

  defp ring_ids_if_needed(user, %{"kind" => "ring"}), do: ring_circle_ids(user)
  defp ring_ids_if_needed(_user, _), do: %{}

  defp member_ids(nil), do: []

  defp member_ids(circle_id) do
    from(e in Bonfire.Data.AccessControl.Encircle, where: e.circle_id == ^circle_id, select: e.subject_id, limit: 1000)
    |> repo().all()
  end

  defp members_by_circle([]), do: %{}

  defp members_by_circle(circle_ids) do
    from(e in Bonfire.Data.AccessControl.Encircle,
      where: e.circle_id in ^circle_ids,
      select: {e.circle_id, e.subject_id}
    )
    |> repo().all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp stereotype_member_ids(user, stereotype) do
    case Circles.get_stereotype_circles(user, stereotype) do
      [%{} = circle | _] -> member_ids(id(circle))
      %{} = circle -> member_ids(id(circle))
      _ -> []
    end
  end

  defp circle_name(circle), do: e(circle, :named, :name, nil) || e(circle, :name, nil) || "Clique"

  defp parse_time(nil), do: nil

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _offset} -> dt
      _ -> nil
    end
  end

  defp parse_time(_), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      v -> String.slice(v, 0, 200)
    end
  end

  defp blank_to_nil(_), do: nil

  defp ok_or({:ok, v}, _), do: {:ok, v}
  defp ok_or(:error, message), do: {:error, message}
end
