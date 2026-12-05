defmodule OrbitalDynamics.CampaignEvidence.Families.StrategyBranch.HandoffRows do
  @moduledoc """
  The Cadence import manifest row of a strategy branch comparison row. Its `env` carries the
  strategy `recommendation` the branch was compared with and the `operational_feedback_context`
  every branch row repeats.
  """

  alias OrbitalDynamics.CadenceImport.{
    BranchEvidenceFields,
    JsonNormalization,
    StrategyRecommendationContext
  }

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env -> "cadence_import:strategy_branch:#{row["branch_id"] || env.rank}" end}},
        {"rank", {:env, :rank}},
        {"import_action",
         {:fun,
          &if(selected?(&1),
            do: "import_strategy_recommendation",
            else: "review_strategy_branch_alternative"
          )}},
        {"import_status",
         {:env_fun, fn row, env -> import_status(selected?(row), approval_status(row, env)) end}},
        {"import_side", {:const, "source"}},
        {"source_review_row_id",
         {:env_fun,
          fn row, env ->
            Map.get(row, "id") || "branch_comparison:#{row["branch_id"] || env.rank}"
          end}},
        {"source_review_type", {:const, "strategy_branch_comparison"}},
        {"source_review_action", {:fun, &review_action/1}},
        {"required_operator_action", {:fun, &review_action/1}},
        {"subject_id", "branch_id"},
        {"recommended_branch_id",
         {:env_fun, fn _row, env -> env.recommendation["recommended_branch_id"] end}},
        {"approval_status", {:env_fun, &approval_status/2}},
        {"eligibility_status",
         {:env_fun, fn row, env -> eligibility(approval_status(row, env), env.recommendation) end}},
        {"authority_context", {:env_fun, &authority_field(&1, &2, "authority_context")}},
        {"authority_context_evaluation",
         {:env_fun, &authority_field(&1, &2, "authority_context_evaluation")}},
        {"review_only", {:fun, &if(counterfactual?(&1), do: true)}},
        {"importable", {:fun, &if(counterfactual?(&1), do: false)}},
        {"cadence_import_status", {:const, "not_applicable"}},
        {"has_cadence_import", {:const, false}},
        {"selected", {:fun, &selected?/1}},
        {"source_window_id",
         {:first, ["source_window_id", "first_resource_pressure_source_window_id"]}},
        {"source_window_type",
         {:first, ["source_window_type", "first_resource_pressure_source_window_type"]}},
        {"source_window", {:first, ["source_window", "first_resource_pressure_source_window"]}},
        {"source_branch_comparison", :row},
        {"source_recommendation", {:env, :recommendation}}
      ],
      passthrough: ~w(
        recommendation_eligibility_status recommendation_eligible
        recommendation_eligibility_rank recommendation_blocker_reasons
        recommendation_counterfactual score score_delta_from_recommended raw_score
        branch_probability expected_score risk_count risk_types high_risk_types
        approval_requirement_count repair_delta_count branch_event_count
        branch_event_types branch_event_trust_boundary_status_counts
        combined_source_branch_ids branch_id branch_ground_station_ids
        branch_scenario_ids branch_target_ids branch_collection_ids branch_product_ids
        branch_payload_ids branch_instrument_ids branch_objective_ids
        branch_objective_types branch_objective_statuses
        branch_source_objective_statuses branch_feedback_sources
        branch_feedback_scopes branch_contact_results branch_realized_statuses
        branch_transition_types branch_transition_categories branch_transition_reasons
        branch_requires_operator_review branch_requires_operator_review_count
        branch_missed_downlink_activity_ids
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
        repair_constraint_warning_ids
      ),
      merge: [
        {:update, &merge_context(&1, &2, &3, :risk)},
        {:update, &merge_context(&1, &2, &3, :resource_pressure)},
        {:update, &merge_context(&1, &2, &3, :readiness_quality_gate)},
        {:take, BranchEvidenceFields.timeline()},
        {:take, BranchEvidenceFields.readiness_quality_gate()},
        {:take, BranchEvidenceFields.contact_allocation()},
        {:merge_env_fun, fn _row, env -> env.operational_feedback_context end}
      ]
    }
  end

  defp selected?(row), do: Map.get(row, "selected", false)
  defp counterfactual?(row), do: row["recommendation_counterfactual"] == true

  defp approval_status(row, env),
    do: Map.get(row, "approval_status") || env.recommendation["approval_status"]

  defp review_action(row),
    do: if(selected?(row), do: "review_strategy_recommendation", else: "review_branch_comparison")

  defp import_status(false, _approval_status), do: "not_applicable"
  defp import_status(true, "auto_approvable"), do: "ready_for_import"
  defp import_status(true, "not_required"), do: "ready_for_import"
  defp import_status(true, _approval_status), do: "review_required_before_import"

  defp eligibility("blocked_by_policy", %{"eligibility_status" => _eligibility}),
    do: "non_eligible"

  defp eligibility(_approval_status, recommendation), do: recommendation["eligibility_status"]

  defp authority_field(%{"recommendation_policy_blocker" => %{} = decision}, _env, field),
    do: decision[field]

  defp authority_field(_row, env, field), do: env.recommendation[field]

  # The selected branch also carries the context of the recommendation it is.
  defp merge_context(built, row, env, kind) do
    if selected?(row) do
      context =
        apply(StrategyRecommendationContext, kind, [
          env.recommendation,
          [stringify_keys: &JsonNormalization.stringify_keys/1]
        ])

      StrategyRecommendationContext.merge(built, context)
    else
      built
    end
  end
end
