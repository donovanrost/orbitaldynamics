defmodule OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_reservation_report.v1",
    family: "station_reservation_report",
    version: 1,
    nested_contracts: ["station_calendar_report.v1"]

  schema_contract_field(description: nil)
  schema_version_field()

  field :model,
        enum([
          "artifact_only_station_reservation_summary",
          "preserved_station_reservation_hold_summary",
          "preserved_station_reservation_hold_import_readiness_summary"
        ]),
        required: true

  field :source, :string, required: true
  field :affected_contact_reservation_count, :integer, required: true, min: 0
  field :provider_calendar_contention_group_count, :integer, required: true, min: 0
  field :reservation_review_count, :integer, required: true, min: 0

  field :reservation_review_status,
        enum(["clear", "review_required"]),
        required: true

  field :station_reservation_match_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_ids, list_of(:stable_id), required: true

  field :affected_contacts,
        list_of(
          nested(
            OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec.AffectedContacts
          )
        ),
        required: true

  field :provider_calendar_contention_groups,
        list_of(
          nested(
            OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec.ProviderCalendarContentionGroups
          )
        ),
        required: true

  field :assumptions, :map, required: true
  field :reservation_ids_by_status, map_of(list_of(:stable_id))
  field :reservation_ids_by_match_status, map_of(list_of(:stable_id))

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.StationReservationValidation.semantics(
        [],
        path,
        artifact,
        "station_reservation_report.v1"
      )
end
