defmodule Bonfire.Click.Trains.BrusselsTime do
  @moduledoc """
  Belgian local time (CET in winter, CEST in summer), which iRail takes for the date and time of a search.

  Worked out from the EU rule (summer time from 01:00 UTC on the last Sunday of March to 01:00 UTC on the last Sunday of October) rather than a time zone database, so it needs nothing installed and has no data to keep up to date.
  """

  @doc "The UTC time as Belgian local time, as a `NaiveDateTime`."
  def from_utc(%DateTime{} = utc) do
    utc
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.to_naive()
    |> NaiveDateTime.add(offset_seconds(utc), :second)
  end

  @doc "The Belgian local date of a UTC time."
  def date(%DateTime{} = utc), do: utc |> from_utc() |> NaiveDateTime.to_date()

  @doc "Today in Belgium."
  def today, do: date(DateTime.utc_now())

  @doc "How far Belgium is ahead of UTC at that moment, in seconds: 3600 in winter, 7200 in summer."
  def offset_seconds(%DateTime{} = utc) do
    year = utc.year
    starts = transition(year, 3)
    ends = transition(year, 10)

    if DateTime.compare(utc, starts) != :lt and DateTime.compare(utc, ends) == :lt,
      do: 7200,
      else: 3600
  end

  @doc "iRail's date (`ddmmyy`) and time (`hhmm`) for a UTC time, in Belgian local time."
  def irail_date_time(%DateTime{} = utc) do
    local = from_utc(utc)

    {pad(local.day) <> pad(local.month) <> pad(rem(local.year, 100)),
     pad(local.hour) <> pad(local.minute)}
  end

  @doc "iRail's date (`ddmmyy`) for a date."
  def irail_date(%Date{} = date),
    do: pad(date.day) <> pad(date.month) <> pad(rem(date.year, 100))

  @doc "A UTC time shown as Belgian clock time, such as \"18:04\"."
  def clock(%DateTime{} = utc) do
    local = from_utc(utc)
    pad(local.hour) <> ":" <> pad(local.minute)
  end

  def clock(_), do: nil

  # 01:00 UTC on the last Sunday of the month
  defp transition(year, month) do
    last = Date.new!(year, month, Date.days_in_month(Date.new!(year, month, 1)))
    # Date.day_of_week: Monday is 1, Sunday is 7
    sunday = Date.add(last, -rem(Date.day_of_week(last), 7))
    DateTime.new!(sunday, ~T[01:00:00], "Etc/UTC")
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
