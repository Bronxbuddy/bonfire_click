defmodule Bonfire.Click.Trains.Status do
  @moduledoc """
  When to ask iRail for a train's live state, and how that state is put into words. No database and no HTTP, so it is easy to test.
  """

  # 3 hours, in milliseconds (also set as `live_window_before` in config)
  @default_window_before 3 * 60 * 60 * 1000

  @doc """
  Whether live times are worth fetching for a pick now: from `window_before` (3 hours by default) before it leaves until it is due to arrive, with 2 hours' margin for delays.
  """
  def live_window?(%{departs_at: departs, arrives_at: arrives}, now \\ DateTime.utc_now(), window_before \\ @default_window_before) do
    opens = DateTime.add(departs, -window_before, :millisecond)
    closes = DateTime.add(arrives || departs, 2 * 60 * 60, :second)
    DateTime.compare(now, opens) != :lt and DateTime.compare(now, closes) != :gt
  end

  @doc """
  The live state as short facts for the page, as `{tone, what, bindings}`, where tone is `:ok`, `:warning` or `:error`, and `what` is one of `:cancelled`, `:on_time`, `:late` (`minutes:`), `:platform` or `:platform_changed` (`platform:`), `:left`, `:arrived`. The page puts them into words in the person's language.

  `nil` (no live data) gives `[]`, and the page shows the planned times alone.
  """
  def describe(nil), do: []

  def describe(%{canceled: true}), do: [{:error, :cancelled, []}]

  def describe(%{} = status) do
    delay =
      case status[:departure_delay] || 0 do
        min when min > 0 -> {:warning, :late, [minutes: min]}
        _ -> {:ok, :on_time, []}
      end

    platform =
      case {status[:platform], status[:platform_changed]} do
        {nil, _} -> nil
        {p, true} -> {:warning, :platform_changed, [platform: p]}
        {p, _} -> {:ok, :platform, [platform: p]}
      end

    progress =
      cond do
        status[:arrived] -> {:ok, :arrived, []}
        status[:left] -> {:ok, :left, []}
        true -> nil
      end

    Enum.reject([delay, platform, progress], &is_nil/1)
  end
end
