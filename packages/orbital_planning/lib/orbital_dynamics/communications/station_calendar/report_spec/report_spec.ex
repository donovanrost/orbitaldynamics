defmodule OrbitalDynamics.Communications.StationCalendar.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_calendar_report.v1",
    family: "station_calendar_report",
    version: 1,
    nested_contracts: ["station_calendar_provider.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "campaign_ground_network_interval_overlay"
  field :input_contact_count, :integer, required: true, min: 0
  field :calendar_entry_count, :integer, required: true, min: 0
  field :affected_contact_count, :integer, required: true, min: 0

  field :affected_contacts,
        list_of(
          nested(OrbitalDynamics.Communications.StationCalendar.ReportSpec.AffectedContacts)
        ),
        required: true

  field :assumptions, :map, required: true, nullable: true
  field :affected_duration_s, :number

  field :calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :duplicate_affected_contact_id_count, :integer, min: 0
  field :duplicate_affected_contact_row_count, :integer, min: 0
  field :affected_contact_availability_counts, map_of(integer(min: 0))
  field :affected_contact_ground_station_counts, map_of(integer(min: 0))
  field :direction_counts, map_of(integer(min: 0))

  field :model_limits,
        list_of(
          enum({OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits})
        ),
        const:
          {:source,
           {OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits}},
        const_message: "must match station calendar report model limits"

  field :provider_calendar_contention_group_count, :integer, min: 0

  field :provider_calendar_contention_groups,
        list_of(
          nested(
            OrbitalDynamics.Communications.StationCalendar.ReportSpec.ProviderCalendarContentionGroups
          )
        )

  field :provider_counteroffer_count, :integer, min: 0
  field :station_calendar_status_counts, map_of(integer(min: 0))
  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :affected_contact_ids_by_reservation_match_status, map_of(list_of(:string))
  field :affected_contact_ids_by_station_calendar_trust_boundary_status, map_of(list_of(:string))

  field :station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.StationReservationValidation.semantics(
        [],
        path,
        artifact,
        "station_calendar_report.v1"
      )
end
