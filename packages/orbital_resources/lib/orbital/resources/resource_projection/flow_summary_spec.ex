defmodule Orbital.Resources.ResourceProjection.FlowSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_projection_flow_summary.v2",
    family: "resource_projection_flow_summary",
    version: 2,
    nested_contracts: ["resource_projection_report.v2"]

  schema_contract_field()
  schema_version_field()

  field(:model, :string,
    required: true,
    const: "artifact_only_selected_activity_resource_flow_summary"
  )

  field(:activity_count, :integer, required: true, min: 0)
  field(:valid_activity_count, :integer, required: true, min: 0)
  field(:invalid_activity_input_count, :integer, required: true, min: 0)
  field(:invalid_activity_input_ids, list_of(:stable_id), required: true)
  field(:input_resource_summary_count, :integer, required: true, min: 0)
  field(:valid_resource_summary_count, :integer, required: true, min: 0)
  field(:invalid_resource_summary_input_count, :integer, required: true, min: 0)
  field(:invalid_resource_summary_input_ids, list_of(:stable_id), required: true)
  field(:projected_resource_count, :integer, required: true, min: 0)
  field(:flow_row_count, :integer, required: true, min: 0)
  field(:resource_flow_status, enum(["clear", "review_required"]), required: true)
  field(:resource_pressure_status, enum(["clear", "review_required"]), required: true)
  field(:resource_pressure_count, :integer, required: true, min: 0)
  field(:resource_pressure_types, list_of(:stable_id), required: true)
  field(:resource_pressure_spacecraft_ids, list_of(:stable_id), required: true)
  field(:resource_pressure_spacecraft_ids_by_type, map_of(list_of(:stable_id)), required: true)
  field(:resource_pressure_activity_ids_by_type, map_of(list_of(:stable_id)), required: true)
  field(:total_storage_produced_mb, :number, required: true)
  field(:total_planned_downlink_mb, :number, required: true)
  field(:total_storage_limited_downlinked_mb, :number, required: true)
  field(:total_unused_downlink_capacity_mb, :number, required: true)
  field(:total_storage_overflow_mb, :number, required: true)
  field(:total_downlink_shortfall_mb, :number, required: true)
  field(:actual_data_volume_evidence_count, :integer, required: true, min: 0)
  field(:total_actual_data_volume_mb, :number, required: true)
  field(:total_data_volume_delta_mb, :number, required: true)
  field(:actual_data_volume_under_delivered_activity_ids, list_of(:stable_id), required: true)
  field(:actual_data_volume_over_delivered_activity_ids, list_of(:stable_id), required: true)
  field(:actual_data_volume_exact_activity_ids, list_of(:stable_id), required: true)
  field(:total_battery_energy_consumed_wh, :number, required: true)
  field(:total_battery_energy_generated_wh, :number, required: true)
  field(:net_battery_energy_delta_wh, :number, required: true)
  field(:peak_battery_overuse_wh, :number, required: true)

  field(:projected_resources, list_of(:map), required: true)

  field(
    :activity_resource_flow,
    list_of(nested(Orbital.Resources.ResourceProjection.ReportSpec.ActivityResourceFlow)),
    required: true
  )

  field(
    :model_limits,
    list_of(enum({Orbital.Resources.ResourceProjection, :capabilities, [], :known_limits})),
    required: true,
    const: {:source, {Orbital.Resources.ResourceProjection, :capabilities, []}, :known_limits},
    const_message: "must match resource projection model limits"
  )

  field :assumptions, :object, required: true do
    field(:subsystem_model_capability_contract, :string, const: "subsystem_model_capability.v1")

    field(
      :subsystem_model_capability_ids,
      list_of(
        enum(
          {Orbital.Resources.ResourceProjection, :capabilities, [],
           :subsystem_model_capability_ids}
        )
      ),
      const:
        {:source, {Orbital.Resources.ResourceProjection, :capabilities, []},
         :subsystem_model_capability_ids},
      const_message: "must match ResourceProjection subsystem model capability IDs"
    )

    field(:subsystem_model_capability_ids_by_resource, map_of(:string),
      const:
        {:source,
         {Orbital.Resources.Contracts.ResourceProjectionAssumptionsContracts,
          :subsystem_model_capability_ids_by_resource, []}},
      const_message: "must match ResourceProjection subsystem model capability IDs by resource"
    )
  end

  field(:source, :string)
  field(:total_projected_storage_remaining_mb, :number)
  field(:minimum_projected_storage_remaining_mb, :number)
  field(:total_projected_downlink_remaining_mb, :number)
  field(:minimum_projected_downlink_remaining_mb, :number)
  field(:latency_status, enum(["clear", "review_required"]))
  field(:latency_evidence_count, :integer, min: 0)
  field(:latency_review_count, :integer, min: 0)
  field(:latency_review_activity_ids, list_of(:stable_id))
  field(:ignored_activity_count, :integer, min: 0)
  field(:ignored_activity_reason_counts, map_of(integer(min: 0)))
  field(:ignored_activity_ids, list_of(:stable_id))
  field(:ignored_activity_ids_by_reason, map_of(list_of(:stable_id)))
  field(:resource_pressure_ground_station_ids_by_type, map_of(list_of(:stable_id)))
  field(:resource_pressure_source_window_ids_by_type, map_of(list_of(:stable_id)))
  field(:resource_pressure_station_calendar_entry_ids_by_type, map_of(list_of(:stable_id)))
  field(:resource_pressure_station_calendar_provider_ids_by_type, map_of(list_of(:stable_id)))

  field(
    :resource_pressure_station_calendar_provider_entry_ids_by_type,
    map_of(list_of(:stable_id))
  )

  field(:resource_pressure_station_calendar_directions_by_type, map_of(list_of(:string)))
  field(:resource_pressure_capacity_fractions_by_type, map_of(list_of(:number)))
  field(:max_planned_latency_s, :number)
  field(:max_actual_latency_s, :number)

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      Orbital.Resources.Contracts.ResourceValidation.validate_resource_projection_flow_summary(
        [],
        path,
        artifact
      )
end
