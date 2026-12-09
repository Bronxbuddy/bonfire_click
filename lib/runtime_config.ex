defmodule Bonfire.Click.RuntimeConfig do
  @moduledoc "Click's settings that the server's admin can change in the instance settings, and their defaults."
  use Bonfire.Common.Localise
  import Bonfire.UI.Common.Modularity.DeclareHelpers

  # off by default: the admin turns it on, for everyone on this server
  declare_settings(:toggle, l("Getting there by train"),
    keys: [Bonfire.Click.Trains, :enabled],
    default_value: false,
    description:
      l(
        "Guests of a plan can share the Belgian train they take to it, see who is on the same train, and its live delays (from the free iRail service). Each person decides who sees their train."
      ),
    scope: :instance
  )

  @behaviour Bonfire.Common.ConfigModule
  def config_module, do: true

  @doc """
  NOTE: you can override this default config in your app's `runtime.exs`, by placing similarly-named config keys below the `Bonfire.Common.Config.LoadExtensionsConfig.load_configs()` line
  """
  def config do
    import Config

    # `CLICK_TRAINS=true` in the server's environment turns trains on without opening the settings
    if System.get_env("CLICK_TRAINS") in ["true", "1", "yes"] do
      config :bonfire_click, Bonfire.Click.Trains, enabled: true
    end
  end
end
