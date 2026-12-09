defmodule Bonfire.Click.Web.Routes do
  @moduledoc "Click's own pages. Each feature's page checks whether that feature is turned on."
  @behaviour Bonfire.UI.Common.RoutesModule

  defmacro __using__(_) do
    quote do
      # pages you need to be signed in to view
      scope "/", Bonfire.Click do
        pipe_through(:browser)
        pipe_through(:user_required)

        # "I'm taking this train" (`Bonfire.Click.Trains`)
        live("/plans/:id/getting-there", Trains.Web.GettingThereLive, as: :click_getting_there)
        # commutes with friends, with no plan
        live("/trains", Trains.Web.MyTrainsLive, as: :click_my_trains)
      end
    end
  end
end
