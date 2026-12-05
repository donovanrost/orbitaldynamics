defmodule OrbitalDynamics.Communications.ContactAllocation.SummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_summary.v1",
    family: "contact_allocation_summary",
    version: 1,
    nested_contracts: ["contact_allocation_report.v1"]

  schema_contract_field(description: nil)
  field :model, :string, required: true, const: "artifact_only_contact_allocation_summary"
  field :source_artifact_type, enum(["contact_allocation_report.v1"]), required: true
  field :input_contact_count, :integer, required: true, min: 0
  field :allocated_contact_count, :integer, required: true, min: 0
  field :returned_allocated_contact_count, :integer, required: true, min: 0
  field :policy_blocked_allocated_contact_count, :integer, required: true, min: 0
  field :deferred_contact_count, :integer, required: true, min: 0
  field :blocked_contact_count, :integer, required: true, min: 0
  field :invalid_contact_input_count, :integer, required: true, min: 0
  field :status_blocked_contact_count, :integer, required: true, min: 0
  field :resource_blocked_contact_count, :integer, required: true, min: 0
  field :duplicate_contact_id_count, :integer, required: true, min: 0
  field :reduced_capacity_pack_group_count, :integer, required: true, min: 0
  field :reduced_capacity_pack_status_counts, map_of(integer(min: 0)), required: true
  field :allocation_status_counts, map_of(integer(min: 0)), required: true
  field :effective_allocation_status_counts, map_of(integer(min: 0)), required: true
  field :allocation_reason_counts, map_of(integer(min: 0)), required: true
  field :contact_ids_by_allocation_reason, map_of(list_of(:stable_id)), required: true
  field :capacity_pack_status_counts, map_of(integer(min: 0)), required: true
  field :capacity_pack_required_capacity_fraction, :number, required: true
  field :capacity_pack_selected_required_capacity_fraction, :number, required: true
  field :capacity_pack_deferred_required_capacity_fraction, :number, required: true

  field :capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0)),
    required: true

  field :required_capacity_fraction_source_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_match_status_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_status_counts, map_of(integer(min: 0)), required: true
  field :station_reserved_by_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_ids, list_of(:stable_id), required: true
  field :station_reservation_expires_at_s, list_of(:number), required: true
  field :station_reservation_expiration_status_counts, map_of(integer(min: 0)), required: true
  field :station_reservation_active_contact_count, :integer, required: true, min: 0
  field :station_reservation_expired_contact_count, :integer, required: true, min: 0
  field :station_reservation_missing_expiration_contact_count, :integer, required: true, min: 0
  field :station_reservation_declared_expiration_contact_count, :integer, required: true, min: 0
  field :station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)), required: true
  field :calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0)), required: true
  field :resource_blocking_dimension_counts, map_of(integer(min: 0)), required: true
  field :allocated_contact_ids, list_of(:stable_id), required: true
  field :allocated_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true
  field :returned_allocated_contact_ids, list_of(:stable_id), required: true

  field :returned_allocated_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :deferred_contact_ids, list_of(:stable_id), required: true
  field :deferred_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true
  field :blocked_contact_ids, list_of(:stable_id), required: true
  field :blocked_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true
  field :policy_blocked_contact_ids, list_of(:stable_id), required: true

  field :policy_blocked_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :invalid_contact_input_ids, list_of(:stable_id), required: true
  field :status_blocked_contact_ids, list_of(:stable_id), required: true
  field :resource_blocked_contact_ids, list_of(:stable_id), required: true

  field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id)),
    required: true

  field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id)),
    required: true

  field :station_pressure_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0)),
    required: true

  field :station_pressure_contact_ids_by_availability, map_of(list_of(:stable_id)), required: true
  field :station_pressure_contact_counts_by_availability, map_of(integer(min: 0)), required: true

  field :station_pressure_contact_ids_by_precedence_availability, map_of(list_of(:stable_id)),
    required: true

  field :station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0)),
    required: true

  field :station_pressure_contact_ids_by_precedence_rank, map_of(list_of(:stable_id)),
    required: true

  field :station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0)),
    required: true

  field :station_reservation_contact_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_contact_ids_by_status, map_of(list_of(:stable_id)), required: true

  field :station_reservation_contact_ids_by_reserved_by, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_ids_by_match_status, map_of(list_of(:stable_id)), required: true
  field :station_reservation_ids_by_status, map_of(list_of(:stable_id)), required: true
  field :station_reservation_ids_by_reserved_by, map_of(list_of(:stable_id)), required: true

  field :station_reservation_contact_ids_by_expiration_status, map_of(list_of(:stable_id)),
    required: true

  field :station_reservation_ids_by_expiration_status, map_of(list_of(:stable_id)), required: true
  field :capacity_pack_contact_ids_by_status, map_of(list_of(:stable_id)), required: true

  field :capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_selected_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_deferred_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0)),
    required: true

  field :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0)), required: true

  field :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0)), required: true

  field :required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id)),
    required: true

  field :reduced_capacity_packed_contact_ids, list_of(:stable_id), required: true
  field :reduced_capacity_deferred_contact_ids, list_of(:stable_id), required: true

  field :rows, list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
    required: true

  field :review_contact_ids, list_of(:stable_id), required: true
  field :review_row_count, :integer, required: true, min: 0

  field :review_rows,
        list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
        required: true

  field :reduced_capacity_pack_groups,
        list_of(
          nested(
            OrbitalDynamics.Communications.ContactAllocation.ReportSpec.ReducedCapacityPackGroups
          )
        ),
        required: true

  field :assumptions, :object, required: true do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"

    field :source, :string, required: true, const: "contact_allocation_report.v1"
    field :operator_authority, :string, required: true, const: "not_granted_by_summary"

    field :capacity_pack_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :capacity_pack_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :capacity_pack_statuses}},
          const_message: "must match ContactAllocation capacity pack statuses"

    field :default_required_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.ContactAllocation.SummarySpec.DefaultRequiredCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :default_required_capacity_value_paths}},
          const_message: "must match ContactAllocation default required capacity value paths"

    field :effective_row_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :effective_row_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :effective_row_statuses}},
          const_message: "must match ContactAllocation effective row statuses"

    field :provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match ContactAllocation provider direction aliases"

    field :reduced_capacity_pack_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :reduced_capacity_pack_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :reduced_capacity_pack_statuses}},
          const_message: "must match ContactAllocation reduced capacity pack statuses"

    field :required_capacity_fraction_source_values,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :required_capacity_fraction_source_values}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :required_capacity_fraction_source_values}},
          const_message: "must match ContactAllocation required capacity fraction source values"

    field :required_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.ContactAllocation.SummarySpec.DefaultRequiredCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :required_capacity_value_paths}},
          const_message: "must match ContactAllocation required capacity value paths"

    field :row_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [], :row_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [], :row_statuses}},
          const_message: "must match ContactAllocation row statuses"

    field :station_availability_precedence, map_of(integer(min: 0)),
      const:
        {:source,
         {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
          :station_availability_precedence}},
      const_message: "must match ContactAllocation station availability precedence"

    field :station_blocking_availability,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :station_blocking_availability}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :station_blocking_availability}},
          const_message: "must match ContactAllocation station blocking availability"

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

    field :station_unavailable_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
               :station_unavailable_aliases}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactAllocation, :capabilities, [],
              :station_unavailable_aliases}},
          const_message: "must match ContactAllocation station unavailable aliases"
  end

  field :source, :string
  field :station_reservation_expiration_now_s, :number
  field :earliest_station_reservation_expires_at_s, :number
  field :station_pressure_contact_ids_by_status, map_of(list_of(:stable_id))
  field :station_pressure_contact_counts_by_status, map_of(integer(min: 0))

  field :station_pressure_contact_ids_by_direction_and_ground_station_id,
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
        "contact_allocation_summary.v1"
      )
end
