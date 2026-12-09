defmodule Bonfire.Click.Web.Routes do
  @moduledoc "Click's own pages. Each feature's page checks whether that feature is turned on."
  @behaviour Bonfire.UI.Common.RoutesModule

  defmacro __using__(_) do
    quote do
      # the Click app's JSON API (`Bonfire.Click.API`); the app signs in with the server's OAuth, like Mastodon apps do
      scope "/api/click/v1", Bonfire.Click.API do
        pipe_through([:basic_json, :load_authorization])

        get("/", Controller, :info)
        get("/people", Controller, :people)
        get("/rings", Controller, :rings)
        get("/cliques", Controller, :cliques)
        post("/cliques", Controller, :create_clique)
        delete("/cliques/:id", Controller, :delete_clique)
        get("/gatherings", Controller, :upcoming)
        post("/gatherings", Controller, :create)
        get("/gatherings/:id", Controller, :show)
        get("/gatherings/:id/ics", Controller, :ics)
        post("/gatherings/:id/answer", Controller, :answer)
        delete("/gatherings/:id/answer", Controller, :unanswer)
        post("/gatherings/:id/bring", Controller, :bring)
        post("/posts", Controller, :post)
      end

      # the Click app itself (built files, served as-is; it signs in through the API above)
      forward("/app", Bonfire.Click.Web.AppStatic)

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
