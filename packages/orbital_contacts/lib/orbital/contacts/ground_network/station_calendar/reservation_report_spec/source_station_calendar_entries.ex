defmodule Orbital.Contacts.GroundNetwork.StationCalendar.ReservationReportSpec.SourceStationCalendarEntries do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [
      {"allOf", [%{"anyOf" => [%{"required" => ["availability"]}, %{"required" => ["status"]}]}]},
      {"anyOf", [%{"required" => ["ground_station_id"]}, %{"required" => ["station_id"]}]}
    ]

  field(:availability, :json_term,
    schema: %{
      "oneOf" => [
        %{
          "enum" => [
            "available",
            "unavailable",
            "outage",
            "down",
            "offline",
            "reduced_capacity",
            "maintenance",
            "reserved",
            "hold",
            "held",
            "on_hold",
            "onhold",
            "reservation_held",
            "reserved_hold",
            "reservation_hold"
          ],
          "type" => "string"
        },
        %{"maximum" => 1.0, "minimum" => 0.0, "type" => "number"}
      ]
    }
  )

  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_pack_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:cost_delta, :number)
  field(:counteroffer_cost_delta, :number)
  field(:counteroffer_end_s, :number)
  field(:counteroffer_ends_at_s, :number)
  field(:counteroffer_id, :stable_id)
  field(:counteroffer_lock_deadline_s, :number)
  field(:counteroffer_negotiation_state, :string)
  field(:counteroffer_reason_code, :string)
  field(:counteroffer_start_s, :number)
  field(:counteroffer_starts_at_s, :number)
  field(:counteroffer_status, :string)
  field(:direction, :string)
  field(:directions, list_of(:string))
  field(:end_s, :number)
  field(:ends_at_s, :number)
  field(:expires_at, :number)
  field(:expires_at_s, :number)
  field(:ground_station_id, :stable_id)
  field(:held_by, :string)
  field(:hold_expires_at_s, :number)
  field(:hold_id, :stable_id)
  field(:hold_owner, :string)
  field(:hold_status, :string)
  field(:id, :stable_id)
  field(:lock_deadline_s, :number)
  field(:negotiation_status, :string)
  field(:offer_id, :stable_id)
  field(:offer_reason_code, :string)
  field(:offer_status, :string)
  field(:offered_end_s, :number)
  field(:offered_ends_at_s, :number)
  field(:offered_start_s, :number)
  field(:offered_starts_at_s, :number)
  field(:price_delta, :number)
  field(:provenance, :map, schema: %{"additionalProperties" => true})
  field(:provider_counteroffer_cost_delta, :number)
  field(:provider_counteroffer_duration_delta_s, :number)
  field(:provider_counteroffer_end_delta_s, :number)
  field(:provider_counteroffer_ends_at_s, :number)
  field(:provider_counteroffer_id, :stable_id)
  field(:provider_counteroffer_lock_deadline_s, :number)

  field(
    :provider_counteroffer_negotiation_state,
    enum(
      {Orbital.Contacts.GroundNetwork.StationCalendar, :capabilities, [],
       :provider_counteroffer_negotiation_states}
    )
  )

  field(:provider_counteroffer_reason_code, :string)
  field(:provider_counteroffer_start_delta_s, :number)
  field(:provider_counteroffer_starts_at_s, :number)
  field(:provider_counteroffer_status, :string)
  field(:provider_reason_code, :string)
  field(:reason_code, :string)
  field(:reservation_expires_at_s, :number)
  field(:reservation_hold_expires_at_s, :number)
  field(:reservation_hold_id, :stable_id)
  field(:reservation_id, :stable_id)
  field(:reservation_status, :string)
  field(:reserved_by, :string)
  field(:schedule_lock_deadline_s, :number)
  field(:start_s, :number)
  field(:starts_at_s, :number)
  field(:station_calendar_directions, list_of(:string))
  field(:station_id, :stable_id)

  field(
    :status,
    enum([
      "available",
      "unavailable",
      "outage",
      "down",
      "offline",
      "reduced_capacity",
      "maintenance",
      "reserved",
      "hold",
      "held",
      "on_hold",
      "onhold",
      "reservation_held",
      "reserved_hold",
      "reservation_hold"
    ])
  )

  field(:trust_boundary, :string)
  field(:valid_until_s, :number)
end
