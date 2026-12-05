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
            enum(
              {OrbitalDynamics.ResourceProjection, :capabilities, [],
               :subsystem_model_capability_ids}
            )
          ),
          const:
            {:source, {OrbitalDynamics.ResourceProjection, :capabilities, []},
             :subsystem_model_capability_ids},
          const_message: "must match ResourceProjection subsystem model capability IDs"

    field :subsystem_model_capability_ids_by_resource, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Contracts.ResourceProjectionAssumptionsContracts,
          :subsystem_model_capability_ids_by_resource, []}},
      const_message: "must match ResourceProjection subsystem model capability IDs by resource"
  end

  field :source, :string

  field :model_limits,
        list_of(enum({OrbitalDynamics.ResourceProjection, :capabilities, [], :known_limits})),
        const: {:source, {OrbitalDynamics.ResourceProjection, :capabilities, []}, :known_limits},
        const_message: "must match resource projection model limits"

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
