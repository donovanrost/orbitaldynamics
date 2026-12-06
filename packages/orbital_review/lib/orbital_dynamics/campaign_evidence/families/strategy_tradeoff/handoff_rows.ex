defmodule OrbitalDynamics.CampaignEvidence.Families.StrategyTradeoff.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a strategy tradeoff review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.HandoffManifest.{BranchEvidenceFields, ImportReadinessPolicy}

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("strategy_tradeoff", nil, nil, has_import: false) ++
          [
            {"source_window_id",
             {:first, ["source_window_id", "first_resource_pressure_source_window_id"]}},
            {"source_window_type",
             {:first, ["source_window_type", "first_resource_pressure_source_window_type"]}},
            {"source_window",
             {:first, ["source_window", "first_resource_pressure_source_window"]}},
            {"import_action", {:const, "review_strategy_tradeoff"}},
            {"import_status", {:bound, :import_status}},
            {"review_only",
             {:fun, fn row -> if row["recommendation_counterfactual"] == true, do: true end}},
            {"importable",
             {:fun, fn row -> if row["recommendation_counterfactual"] == true, do: false end}},
            {"scheduler_handoff_status", {:bound, :scheduler_handoff_status}}
          ],
      passthrough: ~w(
        source subject_id branch_id recommendation_eligibility_status
        recommendation_eligible recommendation_eligibility_rank
        recommendation_blocker_reasons recommendation_counterfactual
        eligibility_status authority_context authority_context_evaluation
        required_operator_action reason dimension baseline recommended delta
        risk_count risk_types high_risk_types branch_event_count branch_event_types
        branch_event_trust_boundary_status_counts combined_source_branch_ids
        branch_ground_station_ids branch_scenario_ids branch_target_ids
        branch_collection_ids branch_product_ids branch_payload_ids
        branch_instrument_ids branch_objective_ids branch_objective_types
        branch_objective_statuses branch_source_objective_statuses
        branch_feedback_sources branch_feedback_scopes branch_contact_results
        branch_realized_statuses branch_transition_types branch_transition_categories
        branch_transition_reasons branch_requires_operator_review
        branch_requires_operator_review_count branch_missed_downlink_activity_ids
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
        branch_station_reservation_match_statuses branch_image_quality_min_score
        branch_image_quality_statuses branch_image_quality_sources
        branch_cloud_cover_max_fraction branch_blur_max_score branch_max_latency_s
        branch_planned_latency_s branch_required_contacts branch_planned_contacts
        branch_required_downlink_mb branch_planned_downlink_mb
        branch_actual_downlink_completion_ratio capacity_pack_group_ids
        capacity_pack_statuses capacity_pack_min_capacity_fraction
        capacity_pack_max_used_fraction capacity_pack_max_required_capacity_fraction
        capacity_pack_total_required_capacity_fraction
        capacity_pack_required_capacity_sources capacity_pack_contact_ids_by_direction
        capacity_pack_selected_contact_ids_by_direction
        capacity_pack_deferred_contact_ids_by_direction
        capacity_pack_required_capacity_fraction_by_direction
        capacity_pack_selected_required_capacity_fraction_by_direction
        capacity_pack_deferred_required_capacity_fraction_by_direction
        target_branch_base_id target_branch_identity
        priority_commitment_required_target_count
        priority_commitment_satisfied_target_count
        priority_commitment_missed_target_count
        priority_commitment_required_target_ids
        priority_commitment_satisfied_target_ids priority_commitment_missed_target_ids
        priority_commitment_required_observation_count
        priority_commitment_planned_observation_count
        priority_commitment_missing_observation_count priority_commitment_ratio
        downlink_completion_required_contacts downlink_completion_planned_contacts
        downlink_completion_required_downlink_mb
        downlink_completion_planned_downlink_mb downlink_completion_ratio
        coverage_observed_target_count revisit_count collection_latency_ratio
        collection_latency_objective_count collection_latency_observation_count
        collection_latency_satisfied_observation_count
        collection_latency_unsatisfied_observation_count feedback_score_adjustment
        contact_success_factor contact_success_factor_source
        contact_success_factor_activity_source observation_success_factor
        observation_success_factor_source observation_success_factor_activity_source
        maneuver_success_factor maneuver_success_factor_source command_success_factor
        command_success_factor_source station_throughput_factor
        station_throughput_factor_source station_throughput_factor_activity_source
        feedback_risk_types fuel_margin thermal_margin_c power_margin storage_margin
        downlink_capacity_margin spacecraft_availability payload_availability
        antenna_availability resource_score_adjustment fuel_preservation_mode
        resource_risk_types resource_pressure_statuses resource_pressure_types
        projected_storage_remaining_mb projected_downlink_remaining_mb
        first_resource_pressure_kinds first_resource_pressure_activity_id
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
        first_resource_pressure_source_window repair_score repair_activity_score
        repair_schedule_churn_penalty repair_schedule_move_penalty
        repair_score_term_keys repair_link_selected_estimated_throughput_mb
        repair_link_selected_capacity_adjusted_throughput_mb
        repair_link_required_downlink_mb repair_link_selected_downlink_shortfall_mb
        repair_link_downlink_requirement_status repair_link_actual_throughput_mb
        repair_link_actual_downlink_completion_ratio
        repair_link_actual_downlink_shortfall_mb
        repair_link_actual_downlink_requirement_status repair_constraint_count
        repair_constraint_row_count repair_constraint_status
        repair_constraint_pass_count repair_constraint_warning_count
        repair_constraint_fail_count repair_constraint_failed_ids
        repair_constraint_warning_ids source_tradeoff source_branch_comparison
      ),
      merge: [
        {:take, BranchEvidenceFields.timeline()},
        {:take, BranchEvidenceFields.readiness_quality_gate()},
        {:take, BranchEvidenceFields.contact_allocation()}
      ],
      bind: &bind/1
    }
  end

  defp bind(row) do
    if row["recommendation_counterfactual"] == true do
      %{scheduler_handoff_status: "not_applicable", import_status: "not_applicable"}
    else
      status = Map.get(row, "scheduler_handoff_status", "present")
      approval = Map.get(row, "approval_status", "operator_review_required")

      %{
        scheduler_handoff_status: status,
        import_status: ImportReadinessPolicy.adapter_import_status(status, approval)
      }
    end
  end
end
