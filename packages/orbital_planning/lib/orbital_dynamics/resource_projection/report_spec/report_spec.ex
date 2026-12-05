defmodule OrbitalDynamics.ResourceProjection.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_projection_report.v1",
    family: "resource_projection_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field :model,
        enum([
          "thin_battery_handoff_resource_projection_fixture",
          "thin_campaign_selected_activity_resource_projection",
          "thin_repaired_activity_resource_projection",
          "thin_selected_activity_resource_projection",
          "thin_stale_derived_margin_resource_projection_fixture",
          "thin_strategy_branch_activity_resource_projection"
        ]),
        required: true

  field :input_resource_summary_count, :integer, required: true, min: 0
  field :activity_count, :integer, required: true, min: 0

  field :projected_resources,
        list_of(nested(OrbitalDynamics.ResourceProjection.ReportSpec.ProjectedResources)),
        required: true

  field :assumptions, :object, required: true do
    field :subsystem_model_capability_contract, :string, const: "subsystem_model_capability.v1"

    field :subsystem_model_capability_ids,
          list_of(
            enum([
              "subsystem.power.battery.energy_storage.planning_grade",
              "subsystem.data_recorder.storage_buffer.planning_grade"
            ])
          ),
          const: [
            "subsystem.power.battery.energy_storage.planning_grade",
            "subsystem.data_recorder.storage_buffer.planning_grade"
          ]

    field :subsystem_model_capability_ids_by_resource, map_of(:string),
      const: %{
        "battery" => "subsystem.power.battery.energy_storage.planning_grade",
        "storage" => "subsystem.data_recorder.storage_buffer.planning_grade"
      }
  end

  field :source, :string

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "externally_supplied_resource_summary",
            "no_subsystem_simulation",
            "thin_time_ordered_resource_roll_forward",
            "battery_projection_uses_declared_activity_energy_only",
            "realized_data_volume_is_evidence_not_state_reconciliation",
            "no_realized_state_resource_reconciliation",
            "no_link_budget_model",
            "no_schedule_mutation"
          ])
        ),
        const: [
          "artifact_level_only",
          "externally_supplied_resource_summary",
          "no_subsystem_simulation",
          "thin_time_ordered_resource_roll_forward",
          "battery_projection_uses_declared_activity_energy_only",
          "realized_data_volume_is_evidence_not_state_reconciliation",
          "no_realized_state_resource_reconciliation",
          "no_link_budget_model",
          "no_schedule_mutation"
        ]

  field :valid_resource_summary_count, :integer, min: 0
  field :invalid_resource_summary_input_count, :integer, min: 0
  field :invalid_resource_summary_input_ids, list_of(:stable_id)
  field :valid_activity_count, :integer, min: 0
  field :invalid_activity_input_count, :integer, min: 0
  field :invalid_activity_input_ids, list_of(:stable_id)
  field :invalid_activity_inputs, list_of(:map)
  field :resource_pressure_count, :integer, min: 0
  field :resource_pressure_types, list_of(:stable_id)
  field :resource_pressure_spacecraft_ids, list_of(:stable_id)
  field :resource_pressure_spacecraft_ids_by_type, map_of(list_of(:stable_id))
  field :resource_pressure_activity_ids_by_type, map_of(list_of(:stable_id))
  field :resource_source_quality_counts, map_of(integer(min: 0))
  field :resource_spacecraft_ids_by_source_quality, map_of(list_of(:stable_id))
  field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :resource_spacecraft_ids_by_trust_boundary_status, map_of(list_of(:stable_id))
  field :warnings, :list

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.ResourceValidation.validate_resource_projection_report(
        [],
        path,
        artifact
      )
end
