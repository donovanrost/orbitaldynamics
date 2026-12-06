defmodule OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :rank, :integer, required: true
  field :branch_id, :stable_id, required: true
  field :score, :number, required: true
  field :score_delta_from_recommended, :number, required: true, nullable: true
  field :selected, :boolean, required: true

  field :approval_status,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :risk_count, :integer, required: true, min: 0
  field :approval_requirement_count, :integer, required: true, min: 0
  field :score_terms, map_of(:number), required: true
  field :antenna_availability, :number
  field :branch_actual_downlink_completion_ratio, :number, min: 0, max: 1
  field :branch_blur_max_score, :number, min: 0.0, max: 1.0
  field :branch_cloud_cover_max_fraction, :number, min: 0.0, max: 1.0
  field :branch_collection_ids, list_of(:stable_id)
  field :branch_contact_allocation_approval_statuses, list_of(:string)
  field :branch_contact_allocation_effective_statuses, list_of(:string)
  field :branch_contact_allocation_policy_classifications, list_of(:string)
  field :branch_contact_allocation_reasons, list_of(:string)
  field :branch_contact_allocation_review_statuses, list_of(:string)
  field :branch_contact_allocation_statuses, list_of(:string)
  field :branch_contact_results, list_of(:string)
  field :branch_directions, list_of(:string)
  field :branch_earliest_starts_at_s, :number
  field :branch_event_count, :integer, min: 0

  field :branch_event_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :branch_event_types, list_of(:string)
  field :branch_feedback_scopes, list_of(:string)
  field :branch_feedback_sources, list_of(:string)
  field :branch_ground_station_ids, list_of(:stable_id)
  field :branch_image_quality_min_score, :number, min: 0.0, max: 1.0
  field :branch_image_quality_sources, list_of(:string)
  field :branch_image_quality_statuses, list_of(:string)
  field :branch_instrument_ids, list_of(:stable_id)
  field :branch_latest_ends_at_s, :number
  field :branch_max_latency_s, :number
  field :branch_missed_downlink_activity_ids, list_of(:stable_id)
  field :branch_objective_ids, list_of(:stable_id)
  field :branch_objective_statuses, list_of(:string)
  field :branch_objective_types, list_of(:string)
  field :branch_partially_timed_source_window_count, :integer, min: 0
  field :branch_partially_timed_source_window_ids, list_of(:stable_id)
  field :branch_payload_ids, list_of(:stable_id)
  field :branch_planned_contacts, :number
  field :branch_planned_downlink_mb, :number
  field :branch_planned_latency_s, :number
  field :branch_probability, :number, min: 0.0, max: 1.0
  field :branch_product_ids, list_of(:stable_id)
  field :branch_realized_statuses, list_of(:string)
  field :branch_required_contacts, :number
  field :branch_required_downlink_mb, :number
  field :branch_requires_operator_review, :boolean
  field :branch_requires_operator_review_count, :integer, min: 0
  field :branch_scenario_ids, list_of(:stable_id)
  field :branch_source_activity_ids, list_of(:stable_id)
  field :branch_source_objective_statuses, list_of(:string)
  field :branch_source_window_bound_count, :integer, min: 0

  field :branch_source_window_bounds,
        list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.BranchSourceWindowBounds))

  field :branch_source_window_count, :integer, min: 0
  field :branch_source_window_ids, list_of(:stable_id)
  field :branch_source_window_timing_coverage_status, enum(["complete", "partial", "untimed"])
  field :branch_station_availabilities, list_of(:string)
  field :branch_station_calendar_directions, list_of(:string)
  field :branch_station_calendar_entry_ids, list_of(:stable_id)
  field :branch_station_calendar_provider_entry_ids, list_of(:stable_id)
  field :branch_station_calendar_provider_ids, list_of(:stable_id)
  field :branch_station_calendar_statuses, list_of(:string)
  field :branch_station_calendar_trust_boundary_statuses, list_of(:string)
  field :branch_station_contention_statuses, list_of(:string)
  field :branch_station_reservation_conflict_contact_ids, list_of(:stable_id)
  field :branch_station_reservation_conflict_match_statuses, list_of(:string)
  field :branch_station_reservation_conflict_reservation_ids, list_of(:stable_id)
  field :branch_station_reservation_expiration_statuses, list_of(:string)
  field :branch_station_reservation_ids, list_of(:stable_id)
  field :branch_station_reservation_match_statuses, list_of(:string)
  field :branch_station_reservation_statuses, list_of(:string)
  field :branch_station_reserved_by, list_of(:string)
  field :branch_target_ids, list_of(:stable_id)
  field :branch_transition_categories, list_of(:string)
  field :branch_transition_reasons, list_of(:string)
  field :branch_transition_types, list_of(:string)
  field :branch_untimed_source_window_count, :integer, min: 0
  field :branch_untimed_source_window_ids, list_of(:stable_id)
  field :candidate_activity_count, :integer, min: 0
  field :capacity_pack_group_ids, list_of(:stable_id)
  field :capacity_pack_max_required_capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_max_used_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_min_capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_required_capacity_sources, list_of(:string)
  field :capacity_pack_statuses, list_of(:string)
  field :capacity_pack_total_required_capacity_fraction, :number, min: 0.0
  field :combined_source_branch_ids, list_of(:stable_id)
  field :coverage_observed_target_count, :integer, min: 0
  field :downlink_capacity_margin, :number
  field :downlink_completion_planned_contacts, :integer, min: 0
  field :downlink_completion_planned_downlink_mb, :number
  field :downlink_completion_ratio, :number, min: 0.0, max: 1.0
  field :downlink_completion_required_contacts, :integer, min: 0
  field :expected_score, :number
  field :feedback_risk_types, list_of(:string)
  field :feedback_score_adjustment, :number
  field :first_resource_pressure_activity_id, :stable_id
  field :first_resource_pressure_activity_type, :string
  field :first_resource_pressure_direction, :string
  field :first_resource_pressure_ground_station_id, :stable_id
  field :first_resource_pressure_kind, :string
  field :first_resource_pressure_kinds, list_of(:string)
  field :first_resource_pressure_starts_at_s, :number
  field :first_resource_pressure_station_calendar_directions, list_of(:string)
  field :first_resource_pressure_station_calendar_entry_id, :stable_id
  field :first_resource_pressure_station_calendar_provider_entry_id, :stable_id
  field :first_resource_pressure_station_calendar_provider_id, :stable_id
  field :fuel_margin, :number
  field :fuel_preservation_mode, :boolean
  field :high_risk_types, list_of(:string)
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :operational_readiness_feedback_keys, list_of(:string)
  field :operational_readiness_feedback_scopes, list_of(:string)
  field :operational_readiness_feedback_sources, list_of(:string)
  field :operational_readiness_gate_classifications, list_of(:string)
  field :operational_readiness_gate_ids, list_of(:string)
  field :operational_readiness_gate_statuses, list_of(:string)
  field :operational_readiness_import_classifications, list_of(:string)
  field :operational_readiness_levels, list_of(:string)
  field :operational_readiness_report_ids, list_of(:string)
  field :operational_readiness_required_operator_actions, list_of(:string)
  field :operational_readiness_source_artifact_ids, list_of(:string)
  field :operational_readiness_source_artifact_types, list_of(:string)
  field :operational_readiness_statuses, list_of(:string)
  field :operational_readiness_trust_boundaries, list_of(:string)
  field :payload_availability, :number
  field :priority_commitment_missed_target_count, :integer, min: 0
  field :priority_commitment_missed_target_ids, list_of(:stable_id)
  field :priority_commitment_required_target_count, :integer, min: 0
  field :priority_commitment_required_target_ids, list_of(:stable_id)
  field :priority_commitment_satisfied_target_count, :integer, min: 0
  field :priority_commitment_satisfied_target_ids, list_of(:stable_id)
  field :projected_battery_overuse_wh, :number
  field :projected_downlink_margin, :number
  field :projected_downlink_remaining_mb, :number
  field :projected_downlink_shortfall_mb, :number
  field :projected_power_margin, :number
  field :projected_storage_margin, :number
  field :projected_storage_overflow_mb, :number
  field :projected_storage_remaining_mb, :number
  field :quality_gate_classifications, list_of(:string)
  field :quality_gate_feedback_keys, list_of(:string)
  field :quality_gate_feedback_scopes, list_of(:string)
  field :quality_gate_feedback_sources, list_of(:string)
  field :quality_gate_ids, list_of(:string)
  field :quality_gate_import_classifications, list_of(:string)
  field :quality_gate_pressure_statuses, list_of(:string)
  field :quality_gate_readiness_levels, list_of(:string)
  field :quality_gate_report_ids, list_of(:string)
  field :quality_gate_required_operator_actions, list_of(:string)
  field :quality_gate_resource_availability_reason_ids, list_of(:string)
  field :quality_gate_source_artifact_ids, list_of(:string)
  field :quality_gate_source_artifact_types, list_of(:string)
  field :quality_gate_source_readiness_report_ids, list_of(:string)
  field :quality_gate_statuses, list_of(:string)
  field :quality_gate_trust_boundaries, list_of(:string)
  field :quality_gate_unavailable_resource_reason_ids, list_of(:string)
  field :raw_score, :number
  field :recommendation_blocker_reasons, list_of(:string)
  field :recommendation_counterfactual, :boolean
  field :recommendation_eligibility_rank, :integer, nullable: true

  field :recommendation_eligibility_status,
        enum(["eligible", "infeasible", "policy_blocked", "infeasible_and_policy_blocked"])

  field :recommendation_eligible, :boolean
  field :recommendation_hard_feasibility, :map
  field :recommendation_policy_blocker, :map, nullable: true
  field :repair_activity_score, :number
  field :repair_delta_count, :integer, min: 0
  field :repair_link_actual_downlink_completion_ratio, :number, min: 0, max: 1
  field :repair_link_actual_downlink_requirement_status, :string
  field :repair_link_actual_downlink_shortfall_mb, :number
  field :repair_link_actual_throughput_mb, :number
  field :repair_link_contact_count, :integer, min: 0
  field :repair_link_selected_capacity_adjusted_throughput_mb, :number
  field :repair_link_selected_contact_count, :integer, min: 0
  field :repair_link_selected_estimated_throughput_mb, :number
  field :repair_schedule_churn_penalty, :number
  field :repair_schedule_move_penalty, :number
  field :repair_score, :number
  field :repair_score_term_count, :integer, min: 0
  field :repair_score_term_keys, list_of(:string)
  field :resource_pressure_statuses, list_of(:string)
  field :resource_pressure_types, list_of(:string)
  field :resource_projection_antenna_unavailable_count, :integer, min: 0
  field :resource_projection_antenna_unavailable_spacecraft_ids, list_of(:stable_id)
  field :resource_projection_availability_pressure_types, list_of(:string)
  field :resource_projection_degraded_payload_unavailable_count, :integer, min: 0
  field :resource_projection_degraded_payload_unavailable_spacecraft_ids, list_of(:stable_id)
  field :resource_projection_flow_count, :integer, min: 0
  field :resource_projection_payload_unavailable_count, :integer, min: 0
  field :resource_projection_payload_unavailable_spacecraft_ids, list_of(:stable_id)
  field :resource_projection_peak_battery_overuse_wh, :number
  field :resource_projection_peak_downlink_shortfall_mb, :number
  field :resource_projection_peak_storage_overflow_mb, :number
  field :resource_projection_peak_unused_downlink_capacity_mb, :number
  field :resource_projection_spacecraft_count, :integer, min: 0
  field :resource_projection_unavailable_spacecraft_count, :integer, min: 0
  field :resource_projection_unavailable_spacecraft_ids, list_of(:stable_id)
  field :resource_projection_warning_count, :integer, min: 0
  field :resource_risk_types, list_of(:string)
  field :resource_score_adjustment, :number
  field :revisit_count, :integer, min: 0
  field :risk_types, list_of(:string)
  field :spacecraft_availability, :number
  field :storage_limited_downlinked_mb, :number
  field :storage_margin, :number
  field :unused_downlink_capacity_mb, :number
end
