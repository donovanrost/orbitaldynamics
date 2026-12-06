defmodule OrbitalDynamics.CampaignEvidence.Families.StrategyRecommendation.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a strategy recommendation review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.HandoffManifest.BranchEvidenceFields
  alias OrbitalDynamics.CampaignEvidence.Families.RiskContext

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("strategy_recommendation", "review_strategy_recommendation", "present",
          has_import: false
        ) ++
          [
            {"recommended_branch_id", {:first, ["recommended_branch_id", "branch_id"]}}
          ],
      passthrough: ~w(
        source subject_id branch_id ranked_branch_ids tradeoff_count risk_count
        risk_types activity_ids scenario_ids ground_station_ids spacecraft_ids
        target_ids collection_ids product_ids payload_ids instrument_ids objective_ids
        objective_types feedback_sources feedback_scopes source_activity_ids
        missed_downlink_activity_ids directions source_window_ids source_window_types
        station_calendar_entry_ids station_calendar_provider_ids
        station_calendar_provider_entry_ids station_calendar_directions
        resource_pressure_statuses resource_pressure_types
        first_resource_pressure_kinds operational_readiness_report_ids
        operational_readiness_source_artifact_types
        operational_readiness_source_artifact_ids operational_readiness_levels
        operational_readiness_import_classifications operational_readiness_statuses
        operational_readiness_gate_ids operational_readiness_gate_statuses
        operational_readiness_gate_classifications
        operational_readiness_required_operator_actions
        operational_readiness_feedback_sources operational_readiness_feedback_scopes
        operational_readiness_feedback_keys operational_readiness_trust_boundaries
        quality_gate_report_ids quality_gate_source_artifact_types
        quality_gate_source_artifact_ids quality_gate_source_readiness_report_ids
        quality_gate_readiness_levels quality_gate_import_classifications
        quality_gate_pressure_statuses quality_gate_ids quality_gate_statuses
        quality_gate_classifications quality_gate_required_operator_actions
        quality_gate_feedback_sources quality_gate_feedback_scopes
        quality_gate_feedback_keys quality_gate_trust_boundaries
        quality_gate_resource_availability_reason_ids
        quality_gate_unavailable_resource_reason_ids candidate_rejection_candidate_ids
        candidate_rejection_activity_ids candidate_rejection_activity_types
        candidate_rejection_scenario_ids candidate_rejection_ground_station_ids
        candidate_rejection_source_window_ids candidate_rejection_source_window_types
        candidate_rejection_statuses candidate_rejection_primary_reasons
        candidate_rejection_reason_ids candidate_rejection_violated_constraints
        candidate_rejection_required_margin_values
        candidate_rejection_actual_margin_values
        candidate_rejection_required_operator_actions
        candidate_rejection_feedback_sources candidate_rejection_feedback_scopes
        candidate_rejection_feedback_keys candidate_rejection_trust_boundaries
        provider_counteroffer_ids provider_counteroffer_statuses
        provider_counteroffer_negotiation_states provider_counteroffer_reason_codes
        provider_counteroffer_cost_deltas provider_counteroffer_lock_deadline_values_s
        provider_counteroffer_starts_at_values_s
        provider_counteroffer_ends_at_values_s
        provider_counteroffer_start_delta_values_s
        provider_counteroffer_end_delta_values_s
        provider_counteroffer_duration_delta_values_s
        provider_counteroffer_plan_impact_statuses
        provider_counteroffer_affected_station_calendar_entry_ids
        provider_counteroffer_affected_provider_entry_ids
        provider_counteroffer_impact_counteroffer_ids
        provider_counteroffer_required_operator_actions
        provider_counteroffer_feedback_sources provider_counteroffer_feedback_scopes
        provider_counteroffer_feedback_keys provider_counteroffer_trust_boundaries
        approval_requirement_count branch_event_count branch_event_types
        branch_event_trust_boundary_status_counts combined_source_branch_ids
        branch_ground_station_ids branch_scenario_ids branch_target_ids
        branch_collection_ids branch_product_ids branch_payload_ids
        branch_instrument_ids branch_objective_ids branch_objective_types
        branch_objective_statuses branch_source_objective_statuses
        branch_feedback_sources branch_feedback_scopes branch_contact_results
        branch_realized_statuses branch_transition_types branch_transition_categories
        branch_transition_reasons branch_requires_operator_review
        branch_requires_operator_review_count branch_missed_downlink_activity_ids
        branch_maneuver_execution_uncertainty_activity_ids
        branch_maneuver_execution_uncertainty_timeline_ids
        branch_maneuver_execution_uncertainty_maneuver_ids
        branch_maneuver_execution_uncertainty_statuses
        branch_maneuver_execution_uncertainty_sources
        branch_maneuver_execution_uncertainty_max_timing_3sigma_s
        branch_maneuver_execution_uncertainty_max_delta_v_3sigma_magnitude_km_s
        branch_timeline_integrity_activity_ids branch_timeline_integrity_timeline_ids
        branch_missing_dependency_activity_ids branch_missing_dependency_timeline_ids
        branch_dependency_cycle_activity_ids branch_dependency_cycle_timeline_ids
        branch_dependency_order_violation_activity_ids
        branch_dependency_order_violation_timeline_ids
        branch_exclusivity_violation_activity_ids
        branch_exclusivity_violation_timeline_ids branch_exclusivity_violation_groups
        branch_source_activity_ids branch_source_window_ids branch_source_window_count
        branch_source_window_bounds branch_source_window_bound_count
        branch_untimed_source_window_ids branch_untimed_source_window_count
        branch_partially_timed_source_window_ids
        branch_partially_timed_source_window_count
        branch_source_window_timing_coverage_status branch_earliest_starts_at_s
        branch_latest_ends_at_s branch_directions branch_station_availabilities
        branch_station_contention_statuses branch_station_calendar_entry_ids
        branch_station_calendar_provider_ids
        branch_station_calendar_provider_entry_ids branch_station_calendar_directions
        branch_station_calendar_statuses
        branch_station_calendar_trust_boundary_statuses branch_station_reservation_ids
        branch_station_reserved_by branch_station_reservation_statuses
        branch_station_reservation_match_statuses
        branch_station_reservation_expiration_statuses branch_image_quality_min_score
        branch_image_quality_statuses branch_image_quality_sources
        branch_cloud_cover_max_fraction branch_blur_max_score branch_max_latency_s
        branch_planned_latency_s branch_required_contacts branch_planned_contacts
        branch_required_downlink_mb branch_planned_downlink_mb capacity_pack_group_ids
        capacity_pack_statuses capacity_pack_min_capacity_fraction
        capacity_pack_max_used_fraction capacity_pack_max_required_capacity_fraction
        capacity_pack_total_required_capacity_fraction
        capacity_pack_required_capacity_sources
        operational_feedback_trust_boundary_status operational_feedback_trust_boundary
        operational_feedback_trust_boundaries
        operational_feedback_field_trust_boundaries operational_feedback_input_keys
        eligibility_status authority_context authority_context_evaluation
        required_operator_action reason source_recommendation
        source_operational_feedback source_operational_feedback_provenance
      ),
      merge: [
        {:take, RiskContext.all_context_keys()},
        {:take, BranchEvidenceFields.timeline()},
        {:take, BranchEvidenceFields.readiness_quality_gate()},
        {:take, BranchEvidenceFields.contact_allocation()}
      ]
    }
  end
end
