defmodule OrbitalDynamics.Communications.StationCalendar.ReportSpec.SourceStationCalendarEntry do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :availability,
        enum(
          {OrbitalDynamics.Communications.StationCalendar, :capabilities, [],
           :availability_values}
        )

  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :directions, list_of(:string)
  field :ends_at_s, :number, nullable: true
  field :ground_station_id, :stable_id
  field :id, :stable_id
  field :provenance, :map, schema: %{"additionalProperties" => true}
  field :provider_counteroffer_cost_delta, :number
  field :provider_counteroffer_duration_delta_s, :number
  field :provider_counteroffer_end_delta_s, :number
  field :provider_counteroffer_ends_at_s, :number
  field :provider_counteroffer_id, :stable_id
  field :provider_counteroffer_lock_deadline_s, :number

  field :provider_counteroffer_negotiation_state,
        enum(
          {OrbitalDynamics.Communications.StationCalendar, :capabilities, [],
           :provider_counteroffer_negotiation_states}
        )

  field :provider_counteroffer_reason_code, :string
  field :provider_counteroffer_start_delta_s, :number
  field :provider_counteroffer_starts_at_s, :number
  field :provider_counteroffer_status, :string
  field :provider_entry_id, :stable_id
  field :provider_id, :stable_id
  field :reservation_id, :stable_id
  field :reservation_status, :string
  field :reserved_by, :string
  field :starts_at_s, :number, nullable: true
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_entry_ambiguous, :boolean

  field :status,
        enum([
          "ambiguous",
          "available",
          "unavailable",
          "reduced_capacity",
          "maintenance",
          "reserved"
        ])

  field :trust_boundary, :string
end
