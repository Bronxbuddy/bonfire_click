defmodule Bonfire.Click.Repo.Migrations.TrainTrips do
  @moduledoc false
  use Ecto.Migration

  def up, do: Bonfire.Click.Trains.Migration.migrate_trips(:up)
  def down, do: Bonfire.Click.Trains.Migration.migrate_trips(:down)
end
