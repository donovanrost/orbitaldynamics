defmodule Orbital.Resources.ResourceProjection.ReportSpec.ProjectedResources do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:spacecraft_id, :stable_id, required: true)
  field(:activity_count, :integer, required: true, min: 0)
  field(:observation_count, :integer, required: true, min: 0)
  field(:downlink_count, :integer, required: true, min: 0)
  field(:estimated_storage_produced_mb, :number, required: true)
  field(:estimated_downlink_mb, :number, required: true)

  field(
    :activity_resource_flow,
    list_of(nested(Orbital.Resources.ResourceProjection.ReportSpec.ActivityResourceFlow))
  )

  field(:antenna_available, :boolean)

  field(
    :approval_requirements,
    list_of(nested(Orbital.Resources.ResourceProjection.ReportSpec.ApprovalRequirements))
  )

  field(
    :approval_rule_matches,
    list_of(nested(Orbital.Resources.ResourceProjection.ReportSpec.ApprovalRuleMatches))
  )

  field(:battery_capacity_wh, :number, min: 0.0)
  field(:battery_energy_used_wh, :number, min: 0.0)
  field(:battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:downlink_capacity_mb, :number)
  field(:effective_activity_count, :integer, min: 0)
  field(:first_resource_pressure_activity_id, :stable_id)
  field(:first_resource_pressure_activity_type, :string)
  field(:first_resource_pressure_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:first_resource_pressure_direction, :string)
  field(:first_resource_pressure_ground_station_id, :stable_id)
  field(:first_resource_pressure_kind, :string)

  field(
    :first_resource_pressure_source_window,
    nested(Orbital.Resources.ResourceProjection.ReportSpec.SourceWindow)
  )

  field(:first_resource_pressure_source_window_id, :stable_id)
  field(:first_resource_pressure_source_window_type, :string)
  field(:first_resource_pressure_starts_at_s, :number)
  field(:first_resource_pressure_station_calendar_directions, list_of(:string))
  field(:first_resource_pressure_station_calendar_entry_id, :stable_id)
  field(:first_resource_pressure_station_calendar_provider_entry_id, :stable_id)
  field(:first_resource_pressure_station_calendar_provider_id, :stable_id)
  field(:fuel_margin, :number)
  field(:ignored_activity_count, :integer, min: 0)
  field(:ignored_activity_ids, list_of(:stable_id))
  field(:incompatible_activity_types, list_of(:string))
  field(:mode, :string)
  field(:payload_available, :boolean)
  field(:policy_decision, nested(Orbital.Resources.ResourceProjection.ReportSpec.PolicyDecision))
  field(:power_margin, :number)
  field(:projected_battery_energy_used_wh, :number, min: 0.0)
  field(:projected_battery_overuse_wh, :number, min: 0.0)
  field(:projected_battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:projected_downlink_margin, :number)
  field(:projected_downlink_remaining_mb, :number)
  field(:projected_downlink_shortfall_mb, :number, min: 0.0)
  field(:projected_power_margin, :number, min: 0.0, max: 1.0)
  field(:projected_storage_margin, :number)
  field(:projected_storage_overflow_mb, :number, min: 0.0)
  field(:projected_storage_remaining_mb, :number)
  field(:projected_storage_used_mb, :number)
  field(:resource_pressure_status, :string)
  field(:resource_pressure_types, list_of(:string))
  field(:resource_provenance, :map, schema: %{"additionalProperties" => true})
  field(:resource_source_quality, :string)
  field(:resource_trust_boundary_status, :string)
  field(:source_window, nested(Orbital.Resources.ResourceProjection.ReportSpec.SourceWindow))
  field(:source_window_id, :stable_id)
  field(:source_window_type, :string)
  field(:starting_battery_energy_used_wh, :number, min: 0.0)
  field(:starting_downlink_margin, :number)
  field(:starting_storage_margin, :number)
  field(:starting_storage_used_mb, :number)
  field(:storage_capacity_mb, :number)
  field(:storage_limited_downlinked_mb, :number, min: 0.0)
  field(:suppressed_activity_types, list_of(:string))
  field(:thermal_margin_c, :number)
  field(:unused_downlink_capacity_mb, :number, min: 0.0)
  field(:warnings, list_of(:string))
end
