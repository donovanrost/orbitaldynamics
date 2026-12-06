defmodule Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.ActivityContext do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id
  field :activity_type, :string

  field :actual_data_rate_throughput_derivation, :object do
    field :actual_data_rate_mb_s, :number
    field :actual_data_rate_mbps, :number
    field :actual_throughput_mb, :number
    field :derivation, :string
    field :duration_s, :number
    field :rate_unit, :string
  end

  field :actual_data_volume_mb, :number
  field :actual_data_volume_shortfall_mb, :number
  field :actual_ends_at_s, :number
  field :actual_starts_at_s, :number
  field :actual_temperature_c, :number
  field :actual_throughput_mb, :number
  field :actual_volume_mb, :number
  field :allow_overlap, :boolean
  field :antenna_available, :boolean
  field :approval_status, :string
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :attitude_error_deg, :number
  field :attitude_mode, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_status, :string
  field :attitude_target_id, :stable_id
  field :battery_capacity_wh, :number
  field :battery_energy_generated_wh, :number, min: 0.0
  field :battery_energy_used_wh, :number
  field :battery_state_of_charge, :number, min: 0.0, max: 1.0
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :boresight_axis, :string
  field :candidate_diff_changed_field_count, :integer, min: 0
  field :candidate_diff_changed_fields, list_of(:string)
  field :candidate_downlink_mb, :number
  field :capacity_pack_capacity_fraction, :number, min: 0.0, max: 1.0
  field :carrier_lock, :boolean
  field :changed_fields, list_of(:string)
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :coding_scheme, :string
  field :collection_id, :stable_id
  field :collection_ids, list_of(:stable_id)
  field :collection_latency_objective_count, :integer, min: 0
  field :collection_latency_objective_ids, list_of(:stable_id)
  field :collection_latency_objective_source, :string
  field :collection_latency_objective_types, list_of(:string)
  field :command_authority_status, :string
  field :command_authorized, :boolean
  field :command_result, :string
  field :command_safety_checked, :boolean
  field :command_safety_status, :string
  field :command_success, :boolean
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :completed_fraction, :number, min: 0.0, max: 1.0
  field :contact_result, :string
  field :contact_success, :boolean
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :cooldown_duration_s, :number, min: 0.0
  field :data_rate_mbps, :number
  field :data_volume_shortfall_mb, :number
  field :degraded, :boolean
  field :delivered_data_volume_mb, :number
  field :delta_v_3sigma_km_s, vector(3)
  field :delta_v_3sigma_magnitude_km_s, :number
  field :delta_v_km_s, vector(3)
  field :delta_v_magnitude_km_s, :number
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_cycle_activity_ids, list_of(:stable_id)
  field :dependency_cycle_timeline_ids, list_of(:stable_id)
  field :dependency_order_violation_activity_ids, list_of(:stable_id)
  field :dependency_order_violation_timeline_ids, list_of(:stable_id)
  field :dependency_timeline_ids, list_of(:stable_id)
  field :derivation_reason, :string
  field :derivation_reasons, list_of(:string)
  field :direction, :string
  field :downlink_margin, :number, min: 0.0, max: 1.0
  field :duplicate_dependency_activity_ids, list_of(:stable_id)
  field :duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :duplicate_exclusivity_timeline_ids, list_of(:stable_id)
  field :duration_s, :number
  field :eb_no_db, :number
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :ends_at_s, :number
  field :estimated_throughput_mb, :number
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :exclusivity_violation_activity_ids, list_of(:stable_id)
  field :exclusivity_violation_group, :string
  field :exclusivity_violation_timeline_ids, list_of(:stable_id)

  field :execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :execution_uncertainty_source, :string
  field :execution_uncertainty_status, :string
  field :feasibility_status, :string
  field :feedback_scope, :string
  field :feedback_source, :string
  field :feedback_status, :string
  field :feedback_weight, :number
  field :feedback_weight_source, :string
  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :frequency_band, :string
  field :fuel_margin, :number, min: 0.0, max: 1.0
  field :ground_station_id, :stable_id
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :incompatible_activity_types, list_of(:string)
  field :instrument_id, :stable_id
  field :instrument_ids, list_of(:stable_id)
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :lighting_detail_model, :string
  field :link_margin_db, :number
  field :link_protocol, :string
  field :link_quality_status, :string
  field :maneuver_result, :string
  field :maneuver_success, :boolean
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string
  field :matched_planned_activity_id, :stable_id
  field :max_operating_temperature_c, :number
  field :min_downlink_mb, :number
  field :min_operating_temperature_c, :number
  field :missing_data_volume_mb, :number
  field :missing_dependency_activity_ids, list_of(:stable_id)
  field :missing_dependency_timeline_ids, list_of(:stable_id)
  field :mode, :string
  field :modulation, :string
  field :objective_id, :stable_id
  field :objective_ids, list_of(:stable_id)
  field :objective_type, :string
  field :observation_objective_count, :integer, min: 0
  field :observation_objective_ids, list_of(:stable_id)
  field :observation_objective_source, :string
  field :observation_objective_types, list_of(:string)
  field :observation_result, :string
  field :observation_success, :boolean
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :off_nadir_angle_deg, :number
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :payload_available, :boolean
  field :payload_id, :stable_id
  field :payload_ids, list_of(:stable_id)
  field :pitch_deg, :number
  field :planned_activity_id, :stable_id
  field :planned_data_volume_mb, :number
  field :planned_estimated_throughput_mb, :number
  field :planned_temperature_c, :number
  field :planned_volume_mb, :number
  field :pointing_confidence, :number, min: 0.0, max: 1.0
  field :pointing_error_deg, :number
  field :pointing_mode, :string
  field :pointing_model, :string
  field :pointing_source, :string
  field :pointing_status, :string
  field :pointing_target_id, :stable_id
  field :polarization, :string
  field :power_margin, :number, min: 0.0, max: 1.0
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :realized_status, :string
  field :received_data_volume_mb, :number
  field :repair_reason, :string
  field :required_authority, :string
  field :required_data_volume_gap_mb, :number
  field :required_data_volume_mb, :number
  field :required_downlink_mb, :number
  field :required_volume_mb, :number
  field :resource_id, :stable_id
  field :roll_deg, :number
  field :scenario_id, :stable_id
  field :score, :number
  field :score_terms, map_of(:number)
  field :selected_data_volume_mb, :number
  field :selected_data_volume_shortfall_mb, :number
  field :selected_downlink_mb, :number
  field :selected_downlink_shortfall_mb, :number
  field :selected_volume_mb, :number
  field :self_dependency_activity_ids, list_of(:stable_id)
  field :self_dependency_timeline_ids, list_of(:stable_id)
  field :setup_duration_s, :number, min: 0.0
  field :slew_angle_deg, :number
  field :snr_db, :number
  field :source_branch_id, :stable_id
  field :source_event_id, :stable_id

  field :source_event_provenance, :object do
    field :adapter, :string
    field :import_adapter, :string
    field :source, :string
    field :trust_boundary, :string
    field :trust_boundary_status, :string
  end

  field :source_event_type, :string
  field :source_station_calendar_entry, :map, schema: %{"additionalProperties" => true}

  field :source_station_calendar_overlaps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :source_target_id, :stable_id
  field :source_timeline_id, :stable_id

  field :source_window, :object do
    field :confidence, :string
    field :duration_s, :number
    field :ends_at_s, :number
    field :event_detector, :string
    field :event_time_tolerance_s, :number
    field :event_timing_policy, :string
    field :ground_station_id, :stable_id
    field :id, :stable_id
    field :max_elevation_deg, :number
    field :max_sample_step_s, :number
    field :minimum_elevation_deg, :number
    field :scenario_id, :stable_id
    field :starts_at_s, :number
    field :target_id, :stable_id
    field :type, :string
  end

  field :source_window_id, :stable_id
  field :source_window_type, :string
  field :spacecraft_available, :boolean
  field :spacecraft_id, :stable_id
  field :starts_at_s, :number
  field :station_availability, :string
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_ambiguous, :boolean
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_overlap_count, :integer, min: 0
  field :station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_reservation_expires_at_s, list_of(:number)
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_trust_boundary_status, :string
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_match_status, :string
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :status, :string
  field :storage_margin, :number, min: 0.0, max: 1.0
  field :suppressed_activity_types, list_of(:string)
  field :symbol_lock, :boolean
  field :target_data_volume_mb, :number
  field :target_downlink_mb, :number
  field :target_id, :stable_id
  field :target_ids, list_of(:stable_id)
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :target_priority_source, :string
  field :target_volume_mb, :number
  field :telemetry_confirmation_required, :boolean
  field :telemetry_confirmation_status, :string
  field :temperature_c, :number
  field :temperature_delta_c, :number
  field :thermal_confidence, :number, min: 0.0, max: 1.0
  field :thermal_margin_c, :number
  field :thermal_model, :string
  field :thermal_source, :string
  field :thermal_status, :string
  field :thermal_zone_id, :stable_id
  field :throughput_completion_fraction, :number, min: 0.0, max: 1.0
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :timeline_integrity_issue_count, :integer, min: 0
  field :timeline_integrity_issue_types, list_of(:string)

  field :timeline_integrity_issues, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :timeline_integrity_status, :string
  field :timing_3sigma_s, :number
  field :trust_boundary, :string
  field :type, :string
  field :yaw_deg, :number
end
