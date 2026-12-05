defmodule OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec.ContactAllocationReport do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "contact_allocation_report.v1"

  field :model, :string, required: true, const: "deterministic_station_contact_allocation"
  field :source, :string, required: true
  field :input_contact_count, :integer, required: true, min: 0
  field :allocated_contact_count, :integer, required: true, min: 0
  field :deferred_contact_count, :integer, required: true, min: 0
  field :blocked_contact_count, :integer, required: true, min: 0

  field :rows, list_of(nested(OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec.Rows)),
    required: true

  field :station_calendar_report, :map, required: true
  field :contact_filter_report, :map, required: true
  field :contact_contention_report, :map, required: true
  field :contact_contention_resolution_report, :map, required: true
  field :assumptions, :map, required: true
  field :allocation_reason_counts, map_of(integer(min: 0))

  field :allocation_status_counts, map_of(integer(min: 0)),
    keys: ["allocated", "deferred", "blocked"]

  field :calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :capacity_pack_contact_ids_by_status, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_required_capacity_fraction, :number, min: 0.0

  field :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_required_capacity_fraction, :number, min: 0.0
  field :capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0))
  field :capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0))
  field :capacity_pack_selected_required_capacity_fraction, :number, min: 0.0

  field :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_status_counts, map_of(integer(min: 0))
  field :duplicate_contact_candidate_count, :integer, min: 0
  field :duplicate_contact_id_count, :integer, min: 0
  field :earliest_station_reservation_expires_at_s, :number

  field :effective_allocation_status_counts, map_of(integer(min: 0)),
    keys: ["allocated", "deferred", "blocked", "policy_blocked"]

  field :invalid_contact_input_count, :integer, min: 0
  field :invalid_contact_input_ids, list_of(:stable_id)

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "declared_ground_network_only",
            "optional_externally_supplied_resource_summary",
            "no_full_realized_contact_reconciliation",
            "no_provider_reservation",
            "no_schedule_mutation",
            "no_approval_workflow",
            "no_link_budget_model"
          ])
        ),
        const: [
          "artifact_level_only",
          "declared_ground_network_only",
          "optional_externally_supplied_resource_summary",
          "no_full_realized_contact_reconciliation",
          "no_provider_reservation",
          "no_schedule_mutation",
          "no_approval_workflow",
          "no_link_budget_model"
        ]

  field :policy_blocked_allocated_contact_count, :integer, min: 0
  field :reduced_capacity_deferred_contact_ids, list_of(:stable_id)
  field :reduced_capacity_pack_group_count, :integer, min: 0

  field :reduced_capacity_pack_groups,
        list_of(
          nested(OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec.ReducedCapacityPackGroups)
        )

  field :reduced_capacity_pack_status_counts, map_of(integer(min: 0))
  field :reduced_capacity_packed_contact_ids, list_of(:stable_id)
  field :required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id))
  field :required_capacity_fraction_source_counts, map_of(integer(min: 0))
  field :resource_blocked_contact_count, :integer, min: 0
  field :resource_blocked_contact_ids, list_of(:stable_id)
  field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id))
  field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id))
  field :resource_blocking_dimension_counts, map_of(integer(min: 0))
  field :resource_filter_report, :map
  field :returned_allocated_contact_count, :integer, min: 0

  field :station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :station_pressure_contact_counts_by_availability, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_status, map_of(integer(min: 0))
  field :station_pressure_contact_ids_by_availability, map_of(list_of(:stable_id))

  field :station_pressure_contact_ids_by_direction_and_ground_station_id,
        map_of(map_of(list_of(:stable_id)))

  field :station_pressure_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :station_pressure_contact_ids_by_precedence_availability, map_of(list_of(:stable_id))
  field :station_pressure_contact_ids_by_precedence_rank, map_of(list_of(:stable_id))
  field :station_pressure_contact_ids_by_status, map_of(list_of(:stable_id))
  field :station_reservation_contact_ids_by_expiration_status, map_of(list_of(:stable_id))
  field :station_reservation_contact_ids_by_match_status, map_of(list_of(:stable_id))
  field :station_reservation_contact_ids_by_reserved_by, map_of(list_of(:stable_id))
  field :station_reservation_contact_ids_by_status, map_of(list_of(:stable_id))
  field :station_reservation_declared_expiration_contact_count, :integer, min: 0
  field :station_reservation_expiration_status_counts, map_of(integer(min: 0))
  field :station_reservation_ids, list_of(:stable_id)
  field :station_reservation_ids_by_expiration_status, map_of(list_of(:stable_id))
  field :station_reservation_ids_by_match_status, map_of(list_of(:stable_id))
  field :station_reservation_ids_by_reserved_by, map_of(list_of(:stable_id))
  field :station_reservation_ids_by_status, map_of(list_of(:stable_id))
  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :station_reservation_missing_expiration_contact_count, :integer, min: 0
  field :station_reservation_statuses, list_of(:string)
  field :station_reserved_bys, list_of(:string)
  field :status_blocked_contact_count, :integer, min: 0
  field :status_blocked_contact_ids, list_of(:stable_id)
end
