defmodule Bonfire.Click.API.Audience do
  @moduledoc """
  Turns the audience a person picked in the Click app into Bonfire boundaries. Plain functions with no database, so the rule is easy to read and to test:

  **Click never shows anything to more people than the person picked.** The only way to get the `public` boundary is to pick `public`; every other choice uses Bonfire's `mentions` boundary (nobody beyond those named) plus the circles or people picked.

  Audiences, as the app sends them:

  - `%{"kind" => "invite", "personIds" => [...]}`: only those people
  - `%{"kind" => "clique", "cliqueId" => id}`: only that circle
  - `%{"kind" => "ring", "ring" => "closest" | "friends"}`: the ring's circle (Friends includes Closest, so both circles)
  - `%{"kind" => "public"}`: anyone

  Anything else is refused, rather than guessed.
  """

  @doc """
  Checks an audience and returns `{:ok, normalised}` or `{:error, message}`. `ring_ids` maps `"closest"` and `"friends"` to the person's ring circle ids; `my_clique_ids` is the set of circles the person owns, so nobody can post into someone else's circle.
  """
  def cast(audience, my_clique_ids \\ MapSet.new())

  def cast(%{"kind" => "public"}, _), do: {:ok, %{"kind" => "public"}}

  def cast(%{"kind" => "invite", "personIds" => ids}, _) when is_list(ids) do
    case ids |> Enum.filter(&(is_binary(&1) and &1 != "")) |> Enum.uniq() do
      [] -> {:error, "Pick at least one person to invite."}
      ids -> {:ok, %{"kind" => "invite", "personIds" => ids}}
    end
  end

  def cast(%{"kind" => "clique", "cliqueId" => id}, my_clique_ids) when is_binary(id) and id != "" do
    if MapSet.member?(my_clique_ids, id),
      do: {:ok, %{"kind" => "clique", "cliqueId" => id}},
      else: {:error, "That clique isn't one of yours."}
  end

  def cast(%{"kind" => "ring", "ring" => ring}, _) when ring in ["closest", "friends"],
    do: {:ok, %{"kind" => "ring", "ring" => ring}}

  def cast(_, _), do: {:error, "Pick who can see it."}

  @doc """
  The options for `Bonfire.Gatherings.Events.create/1` or `Bonfire.Posts.publish/1` for a cast audience: `boundary`, `to_circles` and, for events, `membership` (who may attend: everyone for public, otherwise only the people it is shown to).
  """
  def boundary_opts(audience, ring_ids \\ %{})

  def boundary_opts(%{"kind" => "public"}, _),
    do: [boundary: "public", to_circles: [], membership: "open"]

  def boundary_opts(%{"kind" => "invite", "personIds" => ids}, _),
    do: [boundary: "mentions", to_circles: ids, membership: "invite_only"]

  def boundary_opts(%{"kind" => "clique", "cliqueId" => id}, _),
    do: [boundary: "mentions", to_circles: [id], membership: "invite_only"]

  def boundary_opts(%{"kind" => "ring", "ring" => "closest"}, ring_ids),
    do: [boundary: "mentions", to_circles: compact([ring_ids["closest"]]), membership: "invite_only"]

  def boundary_opts(%{"kind" => "ring", "ring" => "friends"}, ring_ids),
    do: [
      boundary: "mentions",
      to_circles: compact([ring_ids["friends"], ring_ids["closest"]]),
      membership: "invite_only"
    ]

  @doc "A short label for the audience, as shown on a post."
  def label(%{"kind" => "public"}, _), do: "Public"
  def label(%{"kind" => "ring", "ring" => "closest"}, _), do: "Closest"
  def label(%{"kind" => "ring", "ring" => "friends"}, _), do: "Friends"
  def label(%{"kind" => "clique", "cliqueId" => id}, clique_names), do: Map.get(clique_names, id, "A clique")
  def label(%{"kind" => "invite"}, _), do: "People you picked"
  def label(_, _), do: "Only some people"

  defp compact(list), do: Enum.reject(list, &is_nil/1)
end
