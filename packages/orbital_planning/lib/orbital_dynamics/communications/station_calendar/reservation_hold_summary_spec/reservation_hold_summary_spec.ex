defmodule OrbitalDynamics.Communications.StationCalendar.ReservationHoldSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_reservation_hold_summary.v1",
    family: "station_reservation_hold_summary",
    version: 1,
    nested_contracts: ["station_reservation_review_summary.v1"]

  schema_contract_field(description: nil)
  field :model, :string, required: true, const: "artifact_only_station_reservation_hold_summary"
  field :source_artifact_type, enum(["station_reservation_report.v1"]), required: true
  field :source, :string, required: true
  field :reservation_hold_count, :integer, required: true, min: 0
  field :affected_contact_reservation_hold_count, :integer, required: true, min: 0
  field :provider_calendar_contention_hold_count, :integer, required: true, min: 0

  field :reservation_hold_review_status,
        enum(["clear", "review_required"]),
        required: true

  field :reservation_hold_expiration_count, :integer, required: true, min: 0
  field :reservation_hold_expiration_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_hold_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_hold_ids, list_of(:stable_id), required: true
  field :reservation_hold_ids_by_expiration_status, map_of(list_of(:stable_id)), required: true
  field :reservation_hold_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :reservation_hold_ids_by_reserved_by, map_of(list_of(:stable_id)), required: true
  field :reservation_hold_ids_by_row_type, map_of(list_of(:stable_id)), required: true

  field :reservation_hold_contact_ids_by_expiration_status, map_of(list_of(:stable_id)),
    required: true

  field :review_contact_ids, list_of(:stable_id), required: true

  field :review_rows,
        list_of(
          nested(
            OrbitalDynamics.Communications.StationCalendar.ReservationHoldSummarySpec.ReviewRows
          )
        ),
        required: true

  field :assumptions, :map, required: true
  field :earliest_reservation_hold_expires_at_s, :number

  field :model_limits,
        list_of(
          enum({OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits})
        ),
        const:
          {:source,
           {OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits}},
        const_message: "must match station calendar report model limits"

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.StationReservationValidation.semantics(
        [],
        path,
        artifact,
        "station_reservation_hold_summary.v1"
      )
end
