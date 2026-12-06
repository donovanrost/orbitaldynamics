defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a operational timeline review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("operational_timeline", "review_operational_timeline", "present") ++
          [
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"observation_result",
             {:call, :provider_result_artifact_value, ["observation_result"]}},
            {"maneuver_result", {:call, :provider_result_artifact_value, ["maneuver_result"]}},
            {"has_scheduler_handoff",
             {:call, :scheduler_handoff_present,
              [:row, {:default, "scheduler_handoff_status", "present"}]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:first, ["source_activity_context", "activity_context"]}]}},
            {"source_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:first, ["source_activity_context", "activity_context"]}]}}
          ],
      passthrough: ~w(
        source subject_id branch_id activity_id timeline_id scenario_id activity_type
        operational_kind direction spacecraft_id ground_station_id target_id
        resource_id collection_id product_id product_ids payload_id instrument_id
        pointing_mode pointing_target_id boresight_axis off_nadir_angle_deg
        slew_angle_deg slew_rate_deg_s pointing_error_deg pointing_status
        pointing_model pointing_source pointing_confidence attitude_mode
        attitude_target_id roll_deg pitch_deg yaw_deg attitude_error_deg
        attitude_status attitude_model attitude_source attitude_confidence starts_at_s
        ends_at_s status source_approval_status locked required_operator_action reason
        operator_action_reason precondition_status blocked_precondition_count
        review_precondition_count blocked_precondition_types review_precondition_types
        preconditions execution_boundary scheduler_handoff_type scheduler_handoff_id
        scheduler_handoff_contract scheduler_handoff_provider scheduler_handoff_adapter
        scheduler_handoff_adapter_version scheduler_handoff_trust_boundary
        scheduler_handoff_provenance invalid_scheduler_handoff invalid_scheduler_handoff_reason
        source_scheduler_handoff execution_uncertainty_status execution_uncertainty
        timing_3sigma_s delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s
        execution_uncertainty_source link_protocol frequency_band modulation
        coding_scheme polarization data_rate_mbps downlink_rate_mbps data_rate_mb_s
        downlink_rate_mb_s actual_data_rate_mbps actual_downlink_rate_mbps
        actual_data_rate_mb_s actual_downlink_rate_mb_s delivered_rate_mbps
        received_rate_mbps delivered_rate_mb_s received_rate_mb_s actual_duration_s
        actual_contact_duration_s contact_duration_s link_margin_db snr_db eb_no_db
        bit_error_rate packet_loss_rate frame_loss_rate carrier_lock symbol_lock
        link_quality_status eclipse_overlap_fraction planned_eclipse_overlap_fraction
        realized_eclipse_overlap_fraction eclipse_overlap_s planned_eclipse_overlap_s
        realized_eclipse_overlap_s lighting_condition planned_lighting_condition
        realized_lighting_condition lighting_condition_match_status
        lighting_condition_detail lighting_condition_model lighting_detail_model
        lighting_confidence planned_estimated_throughput_mb actual_throughput_mb
        actual_data_rate_throughput_derivation throughput_delta_mb
        throughput_completion_fraction data_volume_mb planned_data_volume_mb
        actual_data_volume_mb data_volume_delta_mb data_volume_completion_fraction
        estimated_data_volume_mb estimated_storage_mb estimated_downlink_mb
        required_downlink_mb collection_ends_at_s planned_delivery_at_s
        actual_delivery_at_s max_latency_s planned_latency_s actual_latency_s
        latency_delta_s latency_margin_s resource_source_quality
        resource_trust_boundary resource_trust_boundary_status resource_provenance
        resource_blocking_dimension fuel_margin thermal_zone_id temperature_c
        planned_temperature_c actual_temperature_c temperature_delta_c
        min_operating_temperature_c max_operating_temperature_c thermal_margin_c
        thermal_status thermal_model thermal_source thermal_confidence power_margin
        storage_margin downlink_margin battery_capacity_wh battery_energy_used_wh
        battery_energy_generated_wh battery_state_of_charge spacecraft_available
        payload_available antenna_available degraded mode incompatible_activity_types
        suppressed_activity_types score score_terms target_priority
        target_priority_source target_priority_objective_ids
        target_priority_objective_type image_quality_score image_quality_status
        image_quality_source cloud_cover_fraction blur_score contact_success
        contact_success_factor contact_success_factor_source command_success
        command_authority_status command_safety_status command_authorized
        command_safety_checked command_success_factor command_success_factor_source
        observation_success observation_success_factor
        observation_success_factor_source feedback_weight feedback_weight_source
        maneuver_success maneuver_success_factor maneuver_success_factor_source
        source_window_id source_window_type station_availability
        station_contention_status station_calendar_entry_id station_calendar_status
        station_calendar_overlap_count station_calendar_overlap_entry_ids
        station_calendar_overlap_availabilities station_calendar_entry_ambiguous
        station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s
        station_calendar_trust_boundary_status trust_boundary provenance
        station_reservation_id station_reservation_expires_at_s station_reserved_by
        station_reservation_status station_reservation_match_status
        schedule_conflict_status exclusivity_group timeline_integrity_status
        timeline_integrity_issue_count timeline_integrity_issue_types
        timeline_integrity_issues missing_dependency_activity_ids
        missing_dependency_timeline_ids self_dependency_activity_ids
        self_dependency_timeline_ids dependency_cycle_activity_ids
        dependency_cycle_timeline_ids dependency_order_violation_activity_ids
        dependency_order_violation_timeline_ids exclusivity_violation_activity_ids
        exclusivity_violation_timeline_ids exclusivity_violation_group
        timeline_identity_collision duplicate_timeline_identity_activity_count
        duplicate_timeline_identity_activity_ids
        duplicate_timeline_identity_activities superseded_required_operator_action
        superseded_operator_action_reason requirement_type required_authority
        policy_bundle_id rule_id escalation_level escalation_queue escalation_role
        sla_s approval_requirements approval_rule_matches source_policy_decision
        source_policy_escalation invalid_activity_input invalid_activity_input_reason
        source_activity dependency_activity_ids dependency_timeline_ids
        exclusive_with_activity_ids exclusive_with_timeline_ids has_source_window
        timeline_identity source_station_calendar_entry
        source_station_calendar_overlaps source_operational_timeline
      )
    }
  end
end
