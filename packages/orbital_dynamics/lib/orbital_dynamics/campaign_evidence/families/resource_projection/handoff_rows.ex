defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a resource projection review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("resource_projection", "review_resource_projection", nil,
          has_import: false
        ) ++
          [
            {"import_status",
             {:call, :adapter_import_status,
              [{:const, "present"}, {:default, "approval_status", "operator_review_required"}]}},
            {"source_window_id",
             {:first, ["source_window_id", "first_resource_pressure_source_window_id"]}},
            {"source_window_type",
             {:first, ["source_window_type", "first_resource_pressure_source_window_type"]}},
            {"source_window",
             {:first, ["source_window", "first_resource_pressure_source_window"]}},
            {"scheduler_handoff_status", {:const, "present"}}
          ],
      passthrough: ~w(
        subject_id activity_id activity_ids activity_type branch_id spacecraft_id
        scenario_id starts_at_s ends_at_s required_operator_action reason
        invalid_activity_input invalid_activity_input_reason
        invalid_resource_summary_input invalid_resource_summary_input_reason
        duplicate_resource_summary_scope mixed_wildcard_resource_summary_scope
        resource_summary_key duplicate_resource_summary_index
        duplicate_resource_summary_count activity_count effective_activity_count
        ignored_activity_count ignored_activity_ids observation_count downlink_count
        storage_limited_downlinked_mb unused_downlink_capacity_mb
        projected_storage_margin projected_storage_remaining_mb
        projected_downlink_margin projected_downlink_remaining_mb
        projected_storage_overflow_mb projected_downlink_shortfall_mb
        projected_power_margin projected_battery_energy_used_wh
        projected_battery_state_of_charge projected_battery_overuse_wh
        resource_pressure_status resource_pressure_types resource_flow_count
        total_battery_energy_consumed_wh total_battery_energy_generated_wh
        net_battery_energy_delta_wh peak_storage_overflow_mb
        peak_downlink_shortfall_mb peak_battery_overuse_wh
        peak_unused_downlink_capacity_mb first_resource_pressure_activity_id
        first_resource_pressure_activity_type first_resource_pressure_kind
        first_resource_pressure_starts_at_s first_resource_pressure_direction
        first_resource_pressure_ground_station_id
        first_resource_pressure_station_calendar_entry_id
        first_resource_pressure_station_calendar_provider_id
        first_resource_pressure_station_calendar_provider_entry_id
        first_resource_pressure_station_calendar_directions
        first_resource_pressure_capacity_fraction
        first_resource_pressure_source_window_id
        first_resource_pressure_source_window_type
        first_resource_pressure_source_window resource_source_quality
        resource_trust_boundary resource_trust_boundary_status resource_provenance
        fuel_margin power_margin thermal_margin_c spacecraft_available
        payload_available antenna_available degraded mode incompatible_activity_types
        suppressed_activity_types warnings requirement_type required_authority
        policy_bundle_id rule_id escalation_level escalation_queue escalation_role
        sla_s approval_requirements approval_rule_matches source_activity
        source_resource_summary source_resource_projection
        source_resource_projection_flow_summary source_policy_decision
        source_policy_escalation
      )
    }
  end
end
