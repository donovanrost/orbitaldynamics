defmodule OrbitalDynamics.Communications.ContactAllocation.ReservationConflictSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_reservation_conflict_summary.v1",
    family: "contact_allocation_reservation_conflict_summary",
    version: 1,
    nested_contracts: ["contact_allocation_report.v1"]

  schema_contract_field(description: nil)

  field :model, :string,
    required: true,
    const: "artifact_only_contact_allocation_reservation_conflict_summary"

  field :source_artifact_type, enum(["contact_allocation_report.v1"]), required: true
  field :input_contact_count, :integer, required: true, min: 0
  field :station_reservation_contact_count, :integer, required: true, min: 0
  field :reservation_conflict_contact_count, :integer, required: true, min: 0
  field :reservation_review_contact_count, :integer, required: true, min: 0
  field :station_reservation_match_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_conflict_match_status_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_status_counts, map_of(integer(min: 0)), required: true
  field :station_reserved_by_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_ids, list_of(:stable_id), required: true
  field :station_reservation_expires_at_s, list_of(:number), required: true
  field :station_reservation_expiration_status_counts, map_of(integer(min: 0)), required: true
  field :reservation_conflict_contact_ids, list_of(:stable_id), required: true
  field :reservation_review_contact_ids, list_of(:stable_id), required: true

  field :station_reservation_contact_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true

  field :reservation_conflict_contact_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_contact_ids_by_status, map_of(list_of(:stable_id)), required: true

  field :station_reservation_contact_ids_by_reserved_by, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_contact_ids_by_expiration_status, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_ids_by_match_status, map_of(list_of(:stable_id)), required: true

  field :reservation_conflict_reservation_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :station_reservation_ids_by_reserved_by, map_of(list_of(:stable_id)), required: true
  field :station_reservation_ids_by_expiration_status, map_of(list_of(:stable_id)), required: true

  field :rows, list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
    required: true

  field :reservation_conflict_rows,
        list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
        required: true

  field :reservation_review_rows,
        list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
        required: true

  field :assumptions, :object, required: true do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"

    field :source, :string, required: true, const: "contact_allocation_report.v1"

    field :operator_authority, :string,
      required: true,
      const: "not_granted_by_reservation_conflict_summary"

    field :provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match ContactAllocation provider direction aliases"

    field :reservation_conflict_match_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :reservation_conflict_match_statuses}
            )
          ),
          const: ["overlap"],
          const_message: "must match ContactAllocation reservation conflict match statuses"

    field :station_reservation_expiration_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :station_reservation_expiration_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :station_reservation_expiration_statuses}},
          const_message: "must match ContactAllocation station reservation expiration statuses"

    field :station_reservation_match_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :station_reservation_match_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :station_reservation_match_statuses}},
          const_message: "must match ContactAllocation station reservation match statuses"
  end

  field :source, :string
  field :station_reservation_expiration_now_s, :number
  field :earliest_station_reservation_expires_at_s, :number
  field :reservation_conflict_contact_ids_by_direction, map_of(list_of(:stable_id))

  field :reservation_conflict_contact_ids_by_direction_and_ground_station_id,
        map_of(map_of(list_of(:stable_id)))

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [], :known_limits}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [], :known_limits}},
        const_message: "must match contact allocation model limits"

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Communications.ContactAllocation.Checks.semantics(
        [],
        path,
        artifact,
        "contact_allocation_reservation_conflict_summary.v1"
      )
end
