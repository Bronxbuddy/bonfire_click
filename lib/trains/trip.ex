defmodule Bonfire.Click.Trains.Trip do
  @moduledoc """
  One train a person takes to a plan: who, which plan, which train on which day, where they get on and off, and who may see it (`visibility`: `"only_me"` or `"going"`, see `Bonfire.Click.Trains.Sharing`). A journey with changes is one row per train, sharing its `leg` order.

  Rows are deleted a few days after the train's date (`Bonfire.Click.Trains.delete_expired/0`), so no travel history is kept.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Bonfire.Click.Trains.Sharing

  @primary_key {:id, Needle.UID, autogenerate: true}
  @foreign_key_type Needle.UID

  schema "bonfire_click_train_trip" do
    belongs_to(:user, Bonfire.Data.Identity.User)
    belongs_to(:event, Needle.Pointer)

    field(:leg, :integer, default: 0)
    field(:vehicle_id, :string)
    field(:vehicle_name, :string)
    field(:service_date, :date)
    field(:from_station_id, :string)
    field(:from_station_name, :string)
    field(:to_station_id, :string)
    field(:to_station_name, :string)
    field(:departs_at, :utc_datetime)
    field(:arrives_at, :utc_datetime)
    field(:visibility, :string, default: "only_me")

    timestamps(updated_at: false, type: :utc_datetime)
  end

  @required [
    :user_id,
    :event_id,
    :leg,
    :vehicle_id,
    :vehicle_name,
    :service_date,
    :from_station_id,
    :from_station_name,
    :to_station_id,
    :to_station_name,
    :departs_at,
    :visibility
  ]

  def changeset(trip \\ %__MODULE__{}, attrs) do
    trip
    |> cast(attrs, @required ++ [:arrives_at])
    |> validate_required(@required)
    |> validate_inclusion(:visibility, Sharing.visibilities())
    |> validate_format(:vehicle_id, ~r/^[A-Za-z0-9.:_\- ]{1,40}$/)
    |> validate_format(:from_station_id, ~r/^[A-Za-z0-9.:_\-]{1,40}$/)
    |> validate_format(:to_station_id, ~r/^[A-Za-z0-9.:_\-]{1,40}$/)
    |> validate_length(:vehicle_name, max: 40)
    |> validate_length(:from_station_name, max: 120)
    |> validate_length(:to_station_name, max: 120)
    |> validate_number(:leg, greater_than_or_equal_to: 0, less_than: 10)
  end
end
