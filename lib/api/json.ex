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
      # names can arrive HTML-escaped (an upstream double-escape), so they are decoded to plain text here and escaped by whoever shows them
      title: (e(event, :post_content, :name, nil) |> plain_text()) || l("An event"),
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

  @doc "A calendar file (iCalendar) for one event, so it works in any calendar app, with or without Click."
  def ics(%{event: event}) do
    info = gathering(%{event: event, guests: []})
    stamp = fn
      nil -> nil
      iso -> with {:ok, dt, _} <- DateTime.from_iso8601(iso), do: Calendar.strftime(DateTime.shift_zone!(dt, "Etc/UTC"), "%Y%m%dT%H%M%SZ"), else: (_ -> nil)
    end

    start = stamp.(info.start)
    finish = stamp.(info[:end]) || start

    [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:-//Click//Click server//EN",
      "BEGIN:VEVENT",
      "UID:#{info.id}@click",
      "DTSTAMP:#{Calendar.strftime(DateTime.utc_now(), "%Y%m%dT%H%M%SZ")}",
      start && "DTSTART:#{start}",
      finish && "DTEND:#{finish}",
      "SUMMARY:#{ics_escape(info.title)}",
      info.place && "LOCATION:#{ics_escape(info.place)}",
      info.description && "DESCRIPTION:#{ics_escape(info.description)}",
      info.url && "URL:#{info.url}",
      "END:VEVENT",
      "END:VCALENDAR"
    ]
    |> Enum.reject(&(&1 in [nil, false]))
    |> Enum.join("\r\n")
  end

  defp ics_escape(text),
    do: text |> String.replace("\\", "\\\\") |> String.replace("\n", "\\n") |> String.replace(~r/([,;])/, "\\\\\\1")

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
