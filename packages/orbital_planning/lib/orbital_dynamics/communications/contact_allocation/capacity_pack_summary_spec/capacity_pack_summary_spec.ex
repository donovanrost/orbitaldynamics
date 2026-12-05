defmodule OrbitalDynamics.Communications.ContactAllocation.CapacityPackSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_capacity_pack_summary.v1",
    family: "contact_allocation_capacity_pack_summary",
    version: 1,
    nested_contracts: ["contact_allocation_report.v1"]

  schema_contract_field(description: nil)

  field :model, :string,
    required: true,
    const: "artifact_only_contact_allocation_capacity_pack_summary"

  field :source_artifact_type, enum(["contact_allocation_report.v1"]), required: true
  field :input_contact_count, :integer, required: true, min: 0
  field :capacity_pack_contact_count, :integer, required: true, min: 0

  field :capacity_pack_review_status,
        enum(["clear", "review_required"]),
        required: true

  field :reduced_capacity_pack_group_count, :integer, required: true, min: 0
  field :reduced_capacity_pack_status_counts, map_of(integer(min: 0)), required: true
  field :capacity_pack_status_counts, map_of(integer(min: 0)), required: true
  field :capacity_pack_contact_ids_by_status, map_of(list_of(:stable_id)), required: true

  field :capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_selected_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_deferred_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true

  field :capacity_pack_required_capacity_fraction, :number, required: true, min: 0.0
  field :capacity_pack_selected_required_capacity_fraction, :number, required: true, min: 0.0
  field :capacity_pack_deferred_required_capacity_fraction, :number, required: true, min: 0.0

  field :capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0)),
    required: true

  field :capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0)),
    required: true

  field :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0)), required: true

  field :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0)), required: true

  field :required_capacity_fraction_source_counts, map_of(integer(min: 0)), required: true

  field :required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id)),
    required: true

  field :reduced_capacity_packed_contact_ids, list_of(:stable_id), required: true
  field :reduced_capacity_deferred_contact_ids, list_of(:stable_id), required: true
  field :capacity_pack_group_ids, list_of(:stable_id), required: true
  field :capacity_pack_group_ids_by_status, map_of(list_of(:stable_id)), required: true

  field :rows, list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
    required: true

  field :reduced_capacity_pack_groups,
        list_of(
          nested(
            OrbitalDynamics.Communications.ContactAllocation.ReportSpec.ReducedCapacityPackGroups
          )
        ),
        required: true

  field :review_rows,
        list_of(nested(OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows)),
        required: true

  field :assumptions, :object, required: true do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"

    field :source, :string, required: true, const: "contact_allocation_report.v1"

    field :operator_authority, :string,
      required: true,
      const: "not_granted_by_capacity_pack_summary"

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
          const_message: "must match ContactAllocation required capacity source values"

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
  end

  field :source, :string
  field :capacity_pack_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_selected_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_deferred_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_contact_ids_by_direction, map_of(list_of(:stable_id))
  field :capacity_pack_selected_contact_ids_by_direction, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_contact_ids_by_direction, map_of(list_of(:stable_id))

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
        "contact_allocation_capacity_pack_summary.v1"
      )
end
