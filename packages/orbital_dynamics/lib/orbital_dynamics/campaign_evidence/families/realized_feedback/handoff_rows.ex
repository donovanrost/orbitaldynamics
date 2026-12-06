defmodule OrbitalDynamics.CampaignEvidence.Families.RealizedFeedback.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a realized feedback review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("realized_feedback", nil, nil) ++
          [
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:first, ["realized_activity_context", "source_activity_context"]}]}},
            {"source_activity_context",
             {:call, :normalize_provider_result_artifact_fields, ["source_activity_context"]}},
            {"observation_result",
             {:call, :provider_result_artifact_value, ["observation_result"]}},
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"maneuver_result", {:call, :provider_result_artifact_value, ["maneuver_result"]}},
            {"import_action", {:fun, &import_action/1}},
            {"import_status", {:env_fun, &import_status/2}},
            {"scheduler_handoff_status", {:bound, :scheduler_handoff_status}},
            {"has_scheduler_handoff", {:env_fun, &has_scheduler_handoff/2}}
          ],
      passthrough: ~w(
        source subject_id branch_id activity_id activity_type required_operator_action
        feedback_status operational_feedback_excluded operational_feedback_status
        operational_feedback_exclusion_reason match_strategy
        ambiguous_planned_timeline_id ambiguous_planned_match_count
        ambiguous_planned_activity_ids ambiguous_planned_activities feedback_kind
        realized_match_count realized_activity_ids realized_statuses
        realized_match_strategies realized_activities planned_timeline_id
        timeline_identity realized_timeline_id realized_activity_id realized_source
        realized_provider realized_source_quality realized_adapter
        realized_adapter_version realized_external_id realized_schema_contract
        realized_trust_boundary realized_received_at realized_ingested_at
        realized_provenance planned_activity realized_activity
        invalid_realized_feedback_input invalid_realized_feedback_input_reason
        invalid_realized_feedback_sections unsupported_realized_status
        invalid_scheduler_handoff invalid_scheduler_handoff_reason source_scheduler_handoff
        realized_activity_context planned_status realized_status status_transition
        planned_protection_decision planned_protection_category
        planned_protection_reason source_protection_decision realized_type direction
        planned_direction realized_direction direction_match_status ground_station_id
        planned_ground_station_id realized_ground_station_id
        ground_station_match_status spacecraft_id target_id planned_target_id
        realized_target_id target_match_status resource_id planned_resource_id
        realized_resource_id resource_match_status identity_match_status
        identity_mismatch_fields identity_mismatch_count collection_id
        planned_collection_id realized_collection_id collection_match_status
        product_id planned_product_id realized_product_id product_match_status
        product_ids planned_product_ids realized_product_ids product_ids_match_status
        payload_id planned_payload_id realized_payload_id payload_match_status
        instrument_id planned_instrument_id realized_instrument_id
        instrument_match_status pointing_target_id planned_pointing_target_id
        realized_pointing_target_id pointing_target_match_status pointing_mode
        planned_pointing_mode realized_pointing_mode pointing_mode_match_status
        boresight_axis planned_off_nadir_angle_deg realized_off_nadir_angle_deg
        off_nadir_angle_delta_deg planned_slew_angle_deg realized_slew_angle_deg
        slew_angle_delta_deg pointing_error_deg pointing_status pointing_model
        pointing_source pointing_confidence attitude_target_id
        planned_attitude_target_id realized_attitude_target_id
        attitude_target_match_status attitude_mode planned_attitude_mode
        realized_attitude_mode attitude_mode_match_status planned_roll_deg
        realized_roll_deg roll_delta_deg planned_pitch_deg realized_pitch_deg
        pitch_delta_deg planned_yaw_deg realized_yaw_deg yaw_delta_deg
        attitude_error_deg attitude_status attitude_model attitude_source
        attitude_confidence link_protocol planned_link_protocol realized_link_protocol
        link_protocol_match_status frequency_band planned_frequency_band
        realized_frequency_band frequency_band_match_status modulation
        planned_modulation realized_modulation modulation_match_status coding_scheme
        planned_coding_scheme realized_coding_scheme coding_scheme_match_status
        polarization planned_polarization realized_polarization
        polarization_match_status data_rate_mbps planned_data_rate_mbps
        realized_data_rate_mbps data_rate_delta_mbps link_margin_db
        planned_link_margin_db realized_link_margin_db link_margin_delta_db snr_db
        planned_snr_db realized_snr_db snr_delta_db eb_no_db planned_eb_no_db
        realized_eb_no_db eb_no_delta_db bit_error_rate planned_bit_error_rate
        realized_bit_error_rate packet_loss_rate planned_packet_loss_rate
        realized_packet_loss_rate frame_loss_rate planned_frame_loss_rate
        realized_frame_loss_rate carrier_lock planned_carrier_lock
        realized_carrier_lock symbol_lock planned_symbol_lock realized_symbol_lock
        link_quality_status planned_link_quality_status realized_link_quality_status
        eclipse_overlap_fraction planned_eclipse_overlap_fraction
        realized_eclipse_overlap_fraction eclipse_overlap_s planned_eclipse_overlap_s
        realized_eclipse_overlap_s lighting_condition planned_lighting_condition
        realized_lighting_condition lighting_condition_match_status
        lighting_condition_detail lighting_condition_model lighting_detail_model
        lighting_confidence image_quality_score planned_image_quality_score
        realized_image_quality_score image_quality_score_delta image_quality_status
        planned_image_quality_status realized_image_quality_status
        image_quality_status_match_status image_quality_source cloud_cover_fraction
        planned_cloud_cover_fraction realized_cloud_cover_fraction
        cloud_cover_fraction_delta blur_score planned_blur_score realized_blur_score
        blur_score_delta source_window_id planned_source_window_id
        realized_source_window_id source_window_match_status source_window_type
        dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids
        exclusive_with_timeline_ids planned_starts_at_s planned_ends_at_s
        actual_starts_at_s actual_ends_at_s start_delta_s end_delta_s
        max_timing_delta_s timing_variance_threshold_s timing_variance_status
        planned_estimated_throughput_mb actual_throughput_mb
        actual_data_rate_throughput_derivation throughput_delta_mb
        throughput_completion_fraction planned_data_volume_mb actual_data_volume_mb
        data_volume_delta_mb data_volume_completion_fraction required_downlink_mb
        collection_ends_at_s planned_delivery_at_s actual_delivery_at_s max_latency_s
        planned_latency_s actual_latency_s latency_delta_s latency_margin_s
        planned_delta_v_km_s realized_delta_v_km_s delta_v_delta_km_s
        planned_delta_v_magnitude_km_s realized_delta_v_magnitude_km_s
        delta_v_magnitude_delta_km_s delta_v_match_status contact_success
        contact_success_factor contact_success_factor_source command_success
        command_success_factor command_success_factor_source command_authority_status
        planned_command_authority_status realized_command_authority_status
        command_authority_status_match_status required_authority
        planned_required_authority realized_required_authority
        required_authority_match_status command_safety_status
        planned_command_safety_status realized_command_safety_status
        command_safety_status_match_status command_authorized
        planned_command_authorized realized_command_authorized
        command_authorized_match_status command_safety_checked
        planned_command_safety_checked realized_command_safety_checked
        command_safety_checked_match_status observation_success
        observation_success_factor observation_success_factor_source feedback_weight
        feedback_weight_source maneuver_success_factor maneuver_success_factor_source
        execution_uncertainty_status execution_uncertainty timing_3sigma_s
        delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s execution_uncertainty_source
        maneuver_success completed_fraction resource_source_quality
        resource_trust_boundary resource_trust_boundary_status resource_provenance
        resource_blocking_dimension fuel_margin thermal_zone_id temperature_c
        planned_temperature_c actual_temperature_c temperature_delta_c
        min_operating_temperature_c max_operating_temperature_c thermal_margin_c
        thermal_status thermal_model thermal_source thermal_confidence power_margin
        storage_margin downlink_margin battery_capacity_wh battery_energy_used_wh
        battery_energy_generated_wh battery_state_of_charge spacecraft_available
        planned_spacecraft_available realized_spacecraft_available
        spacecraft_available_match_status payload_available planned_payload_available
        realized_payload_available payload_available_match_status antenna_available
        planned_antenna_available realized_antenna_available
        antenna_available_match_status degraded planned_degraded realized_degraded
        degraded_match_status mode planned_mode realized_mode mode_match_status
        incompatible_activity_types suppressed_activity_types station_availability
        station_contention_status capacity_fraction capacity_fraction_min
        capacity_fraction_max station_calendar_entry_id station_calendar_provider_id
        station_calendar_provider_entry_id station_calendar_directions
        station_calendar_status station_calendar_overlap_count
        station_calendar_overlap_entry_ids station_calendar_overlap_availabilities
        station_calendar_entry_ambiguous station_calendar_ambiguous_entry_count
        station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s provider_counteroffer_id
        provider_counteroffer_status provider_counteroffer_negotiation_state
        provider_counteroffer_reason_code provider_counteroffer_cost_delta
        provider_counteroffer_lock_deadline_s provider_counteroffer_starts_at_s
        provider_counteroffer_ends_at_s provider_counteroffer_start_delta_s
        provider_counteroffer_end_delta_s provider_counteroffer_duration_delta_s
        station_calendar_trust_boundary_status source_station_calendar_entry
        source_station_calendar_overlaps station_reservation_id
        station_reservation_expires_at_s station_reserved_by
        station_reservation_status station_reservation_match_status
        scheduler_handoff_type scheduler_handoff_id scheduler_handoff_contract
        planned_operator_action planned_operator_action_reason
        superseded_planned_operator_action superseded_planned_operator_action_reason
        timeline_integrity_status timeline_integrity_issue_count
        timeline_integrity_issue_types timeline_integrity_issues
        invalid_activity_input invalid_activity_input_reason
        missing_dependency_activity_ids missing_dependency_timeline_ids
        self_dependency_activity_ids self_dependency_timeline_ids
        dependency_cycle_activity_ids dependency_cycle_timeline_ids
        dependency_order_violation_activity_ids
        dependency_order_violation_timeline_ids exclusivity_violation_activity_ids
        exclusivity_violation_timeline_ids exclusivity_violation_group source_feedback
      ),
      bind: &bind/1
    }
  end

  defp approval_status(row), do: Map.get(row, "approval_status", "operator_review_required")

  defp import_action(row) do
    case approval_status(row) do
      "not_required" -> "record_realized_feedback"
      _approval_status -> "review_realized_feedback"
    end
  end

  defp import_status(row, env) do
    case env.bound.scheduler_handoff_status do
      "invalid" -> "review_required_before_import"
      "missing" -> "blocked_missing_scheduler_handoff"
      _status -> env.functions.adapter_import_status.("present", approval_status(row))
    end
  end

  defp has_scheduler_handoff(%{"has_scheduler_handoff" => value}, _env) when is_boolean(value),
    do: value

  defp has_scheduler_handoff(_row, %{bound: %{scheduler_handoff_status: "present"}}), do: true
  defp has_scheduler_handoff(_row, _env), do: false

  defp bind(row),
    do: %{scheduler_handoff_status: row["scheduler_handoff_status"] || "not_applicable"}
end
