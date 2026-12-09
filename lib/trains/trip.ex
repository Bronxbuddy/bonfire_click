defmodule Bonfire.Click.Trains.Trip do
  @moduledoc """
  One train a person takes: who, which train on which day, where they get on and off, and who may see it (see `Bonfire.Click.Trains.Sharing`). A journey with changes is one row per train, the rows sharing a `journey_id`, in `leg` order.

  Either to a plan (`event_id` set; `visibility` `"only_me"` or `"going"`), or a commute with no plan (`event_id` nil; `visibility` `"only_me"` or `"circles"`, with the person's own circles in `circle_ids`).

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

    field(:journey_id, Needle.UID)
    field(:circle_ids, {:array, Needle.UID}, default: [])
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
    :journey_id,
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
    |> cast(attrs, @required ++ [:arrives_at, :event_id, :circle_ids])
    |> validate_required(@required)
    |> validate_visibility()
    |> validate_format(:vehicle_id, ~r/^[A-Za-z0-9.:_\- ]{1,40}$/)
    |> validate_format(:from_station_id, ~r/^[A-Za-z0-9.:_\-]{1,40}$/)
    |> validate_format(:to_station_id, ~r/^[A-Za-z0-9.:_\-]{1,40}$/)
    |> validate_length(:vehicle_name, max: 40)
    |> validate_length(:from_station_name, max: 120)
    |> validate_length(:to_station_name, max: 120)
    |> validate_number(:leg, greater_than_or_equal_to: 0, less_than: 10)
  end

  # a plan's train is seen by its guests, a commute by the person's circles; never the other way round
  defp validate_visibility(changeset) do
    kind = if get_field(changeset, :event_id), do: :plan, else: :commute
    changeset = validate_inclusion(changeset, :visibility, Sharing.visibilities(kind))

    case {get_field(changeset, :visibility), get_field(changeset, :circle_ids) || []} do
      {"circles", []} -> add_error(changeset, :circle_ids, "pick at least one circle")
      {"circles", _} -> changeset
      {_, _} -> put_change(changeset, :circle_ids, [])
    end
  end
end
