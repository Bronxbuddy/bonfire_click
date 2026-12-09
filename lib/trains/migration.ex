defmodule Bonfire.Click.Trains.Migration do
  @moduledoc false
  use Ecto.Migration
  import Needle.Migration

  @table :bonfire_click_train_trip

  def migrate_trips(dir \\ direction())

  def migrate_trips(:up) do
    create_if_not_exists table(@table, primary_key: false) do
      add_pointer_pk()
      # strong: a pick goes when the person or the plan is deleted
      add_pointer(:user_id, :strong, Needle.Pointer, null: false)
      # nil for a commute, which belongs to no plan
      add_pointer(:event_id, :strong, Needle.Pointer, null: true)
      # the rows of one journey (one per train)
      add(:journey_id, :uuid, null: false)
      # for a commute shared with circles: the person's own circles that may see it
      add(:circle_ids, {:array, :uuid}, null: false, default: [])
      add(:leg, :integer, null: false, default: 0)
      add(:vehicle_id, :string, null: false)
      add(:vehicle_name, :string, null: false)
      add(:service_date, :date, null: false)
      add(:from_station_id, :string, null: false)
      add(:from_station_name, :string, null: false)
      add(:to_station_id, :string, null: false)
      add(:to_station_name, :string, null: false)
      add(:departs_at, :utc_datetime, null: false)
      add(:arrives_at, :utc_datetime)
      add(:visibility, :string, null: false, default: "only_me")
      timestamps(updated_at: false, type: :utc_datetime)
    end

    # a person's picks for a plan (shown and replaced together)
    create_if_not_exists(index(@table, [:event_id, :user_id]))
    # a person's commutes, and one journey's rows
    create_if_not_exists(index(@table, [:user_id, :service_date]))
    create_if_not_exists(index(@table, [:journey_id]))
    # commutes shared with a circle the viewer is in
    create_if_not_exists(index(@table, [:circle_ids], using: "GIN"))
    # deleting old picks
    create_if_not_exists(index(@table, [:service_date]))
  end

  def migrate_trips(:down) do
    drop_if_exists(table(@table))
  end
end
