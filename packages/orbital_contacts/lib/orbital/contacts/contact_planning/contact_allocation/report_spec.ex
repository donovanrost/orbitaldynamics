defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_report.v2",
    family: "contact_allocation_report",
    version: 2,
    nested_contracts: [
      "policy_decision.v2",
      "approval_requirement.v2",
      "station_calendar_report.v2",
      "contact_filter_report.v2",
      "contact_contention_report.v2",
      "contact_contention_resolution_report.v2"
    ]

  alias Orbital.Contacts.ContactPlanning.ContactAllocation

  @model_limits {ContactAllocation, :capabilities, [], :known_limits}

  schema_contract_field()
  field(:model, :string, required: true, const: "deterministic_station_contact_allocation")
  field(:source, :string, required: true)
  field(:input_contact_count, :integer, required: true, min: 0)
  field(:allocated_contact_count, :integer, required: true, min: 0)
  field(:deferred_contact_count, :integer, required: true, min: 0)
  field(:blocked_contact_count, :integer, required: true, min: 0)

  field(
    :rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field(:station_calendar_report, :map, required: true)
  field(:contact_filter_report, :map, required: true, nullable: true)
  field(:contact_contention_report, :map, required: true, nullable: true)
  field(:contact_contention_resolution_report, :map, required: true, nullable: true)
  field(:assumptions, :map, required: true)
  field(:returned_allocated_contact_count, :integer, min: 0)
  field(:policy_blocked_allocated_contact_count, :integer, min: 0)
  field(:status_blocked_contact_count, :integer, min: 0)
  field(:resource_blocked_contact_count, :integer, min: 0)
  field(:duplicate_contact_candidate_count, :integer, min: 0)
  field(:duplicate_contact_id_count, :integer, min: 0)
  field(:invalid_contact_input_count, :integer, min: 0)
  field(:invalid_contact_input_ids, list_of(:stable_id))
  field(:resource_blocked_contact_ids, list_of(:stable_id))
  field(:resource_blocking_dimension_counts, map_of(integer(min: 0)))
  field(:resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id)))
  field(:resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id)))
  field(:status_blocked_contact_ids, list_of(:stable_id))
  field(:reduced_capacity_pack_group_count, :integer, min: 0)

  field(
    :reduced_capacity_pack_groups,
    list_of(
      nested(
        Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.ReducedCapacityPackGroups
      )
    )
  )

  field(:reduced_capacity_pack_status_counts, map_of(integer(min: 0)))
  field(:capacity_pack_status_counts, map_of(integer(min: 0)))
  field(:capacity_pack_required_capacity_fraction, :number, min: 0.0)
  field(:capacity_pack_selected_required_capacity_fraction, :number, min: 0.0)
  field(:capacity_pack_deferred_required_capacity_fraction, :number, min: 0.0)
  field(:capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0)))
  field(:capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0)))

  field(
    :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
    map_of(number(min: 0.0))
  )

  field(
    :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
    map_of(number(min: 0.0))
  )

  field(:capacity_pack_contact_ids_by_status, map_of(list_of(:stable_id)))
  field(:required_capacity_fraction_source_counts, map_of(integer(min: 0)))
  field(:required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id)))
  field(:reduced_capacity_packed_contact_ids, list_of(:stable_id))
  field(:reduced_capacity_deferred_contact_ids, list_of(:stable_id))
  field(:station_pressure_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0)))
  field(:station_pressure_contact_ids_by_availability, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_availability, map_of(integer(min: 0)))
  field(:station_pressure_contact_ids_by_precedence_availability, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0)))
  field(:station_pressure_contact_ids_by_precedence_rank, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0)))
  field(:station_pressure_contact_ids_by_status, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_status, map_of(integer(min: 0)))

  field(
    :station_pressure_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(:allocation_status_counts, map_of(integer(min: 0)),
    keys: {ContactAllocation, :capabilities, [], :row_statuses}
  )

  field(:effective_allocation_status_counts, map_of(integer(min: 0)),
    keys: {ContactAllocation, :capabilities, [], :effective_row_statuses}
  )

  field(:allocation_reason_counts, map_of(integer(min: 0)))
  field(:station_reservation_match_status_counts, map_of(integer(min: 0)))
  field(:station_reservation_ids, list_of(:stable_id))
  field(:station_reservation_expiration_status_counts, map_of(integer(min: 0)))
  field(:station_reservation_declared_expiration_contact_count, :integer, min: 0)
  field(:station_reservation_missing_expiration_contact_count, :integer, min: 0)
  field(:earliest_station_reservation_expires_at_s, :number)
  field(:station_reservation_contact_ids_by_expiration_status, map_of(list_of(:stable_id)))
  field(:station_reservation_ids_by_expiration_status, map_of(list_of(:stable_id)))
  field(:station_reservation_contact_ids_by_match_status, map_of(list_of(:stable_id)))
  field(:station_reservation_contact_ids_by_status, map_of(list_of(:stable_id)))
  field(:station_reservation_contact_ids_by_reserved_by, map_of(list_of(:stable_id)))
  field(:station_reservation_ids_by_match_status, map_of(list_of(:stable_id)))
  field(:station_reservation_ids_by_status, map_of(list_of(:stable_id)))
  field(:station_reservation_ids_by_reserved_by, map_of(list_of(:stable_id)))
  field(:station_reserved_bys, list_of(:string))
  field(:station_reservation_statuses, list_of(:string))

  field(:station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]
  )

  field(:calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]
  )

  field(:resource_filter_report, :map)

  field(:model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match contact allocation model limits"
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.semantics(
        [],
        path,
        artifact,
        "contact_allocation_report.v2"
      )
end
