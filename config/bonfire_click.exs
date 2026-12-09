import Config

# "I'm taking this train" (`Bonfire.Click.Trains`): guests of a plan share the Belgian train they take, see who is on the same one, and its live delay, from the free iRail API (https://docs.irail.be).
config :bonfire_click, Bonfire.Click.Trains,
  # off until the server's admin switches it on (Settings > Instance > "Getting there by train"), or here with `true`
  enabled: false,
  # iRail's address; change only if iRail moves
  api_base: "https://api.irail.be/v1",
  # how long one train's live stops are kept before asking iRail again, shared by everyone viewing it
  live_cache_ttl: to_timeout(second: 60),
  # live times are fetched from this long before the train leaves until it arrives
  live_window_before: to_timeout(hour: 3),
  # train picks are deleted this many days after the train's date
  keep_days: 2
