defmodule Bonfire.Click.API.JSON do
  @moduledoc "Turns Bonfire's people and events into the JSON shapes the Click app reads (`app/src/data/types.ts` in the click repo)."
  use Bonfire.Common.Utils

  @doc "A person: id, name, handle, whether they are on another server, and their picture."
  def person(user) do
    username = e(user, :character, :username, nil)
    remote? = not is_nil(e(user, :character, :peered, nil))

    %{
      id: id(user),
      name: e(user, :profile, :name, nil) || username || "Someone",
      handle: username && "@" <> username,
      remote: remote?,
      avatar: maybe_apply(Bonfire.Common.Media, :avatar_url, [user], fallback_return: nil)
    }
  end

  @doc "A gathering, from what `Bonfire.Click.API` prepared: the event, the guests the viewer may see, and the counts."
  def gathering(%{event: event, guests: guests}) do
    info = e(event, :extra_info, :info, nil) || %{}
    audience = info["click_audience"] || %{"kind" => "invite", "personIds" => []}

    %{
      id: id(event),
      kind: info["click_kind"] || "event",
      title: e(event, :post_content, :name, nil) || l("An event"),
      description: e(event, :post_content, :html_body, nil) |> plain_text(),
      start: e(event, :time_span, :has_beginning, nil) |> iso(),
      end: e(event, :time_span, :has_end, nil) |> iso(),
      place: e(event, :primary_geolocation, :geolocation, :name, nil),
      hostId: e(event, :created, :creator_id, nil),
      audience: audience,
      color: nil,
      guests: guests,
      bring:
        for item <- info["click_bring"] || [] do
          %{id: item["id"], label: item["label"], personId: item["person_id"]}
        end,
      chat: [],
      url: Bonfire.Common.URIs.canonical_url(event)
    }
  end

  defp iso(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp iso(%NaiveDateTime{} = dt), do: NaiveDateTime.to_iso8601(dt) <> "Z"
  defp iso(_), do: nil

  defp plain_text(nil), do: nil
  defp plain_text(""), do: nil

  defp plain_text(html) when is_binary(html) do
    html
    |> String.replace(~r/<br\s*\/?>|<\/p>/i, "\n")
    |> String.replace(~r/<[^>]*>/, "")
    |> String.replace(["&amp;", "&lt;", "&gt;", "&quot;", "&#39;"], fn
      "&amp;" -> "&"
      "&lt;" -> "<"
      "&gt;" -> ">"
      "&quot;" -> "\""
      "&#39;" -> "'"
    end)
    |> String.trim()
    |> case do
      "" -> nil
      text -> text
    end
  end
end
