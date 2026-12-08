defmodule Orbital.Replanning.StrategyRecommendationPressureHandoffContentionTest do
  use Orbital.Replanning.StrategyRecommendationPressureHandoffCase, async: true

  test "contention-resolution selected-contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_selected_contact_ids",
      {"contact_id", "dl_capacity_overflow"},
      "selected_contact_id",
      ["dl_capacity_selected"],
      ["stale_dl_capacity_selected"]
    )
  end

  test "contention-resolution scenario identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_scenario_ids",
      {"contact_id", "dl_capacity_overflow"},
      "scenario_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contention-resolution spacecraft identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_spacecraft_ids",
      {"contact_id", "dl_capacity_overflow"},
      "spacecraft_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contention-resolution ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_ground_station_ids",
      {"contact_id", "dl_capacity_overflow"},
      "ground_station_id",
      ["equator_prime"],
      ["stale_equator_prime"]
    )
  end

  test "contention-resolution source-activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_source_activity_ids",
      {"contact_id", "dl_capacity_overflow"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_capacity_overflow"],
      ["stale_dl_capacity_overflow"]
    )
  end

  test "contention-resolution source-window identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_source_window_ids",
      {"contact_id", "dl_capacity_overflow"},
      "source_window_id",
      ["window_capacity_overflow"],
      ["stale_window_capacity_overflow"]
    )
  end

  test "contention-resolution required-contact demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_required_contact_values",
      {"contact_id", "dl_capacity_overflow"},
      "required_contacts",
      [1],
      [2]
    )
  end

  test "contention-resolution planned-contact demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_planned_contact_values",
      {"contact_id", "dl_capacity_overflow"},
      "planned_contacts",
      [0],
      [1]
    )
  end

  test "contention-resolution required-downlink demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_required_downlink_values_mb",
      {"contact_id", "dl_capacity_overflow"},
      "required_downlink_mb",
      [47.0],
      [48.0]
    )
  end

  test "contention-resolution planned-downlink demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_planned_downlink_values_mb",
      {"contact_id", "dl_capacity_overflow"},
      "planned_downlink_mb",
      [0.0],
      [1.0]
    )
  end

  test "contention-resolution start bound remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_start_values_s",
      {"contact_id", "dl_capacity_overflow"},
      "starts_at_s",
      [1_560.0],
      [1_559.0]
    )
  end

  test "contention-resolution end bound remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_end_values_s",
      {"contact_id", "dl_capacity_overflow"},
      "ends_at_s",
      [1_620.0],
      [1_621.0]
    )
  end

  test "contention-resolution selected priority source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_selected_priority_sources",
      {"contact_id", "dl_capacity_overflow"},
      "selected_priority_source",
      ["policy_contact_priority"],
      ["stale_contact_priority"]
    )
  end

  test "contention-resolution selection reason remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_selection_reasons",
      {"contact_id", "dl_capacity_overflow"},
      "selection_reason",
      ["highest_priority_highest_score"],
      ["stale_selection_reason"]
    )
  end

  test "contention-resolution selection rule remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_resolution_selection_rules",
      {"contact_id", "dl_capacity_overflow"},
      "resolution_selection_rule",
      ["highest_priority_highest_score"],
      ["stale_selection_rule"]
    )
  end

  test "contention-resolution priority override count remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_priority_override_count_values",
      {"contact_id", "dl_capacity_overflow"},
      "resolution_priority_override_count",
      [2],
      [3]
    )
  end

  test "contention-resolution priority override contacts remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_priority_override_contact_ids",
      {"contact_id", "dl_capacity_overflow"},
      "resolution_priority_override_contact_ids",
      ["dl_capacity_selected", "dl_capacity_overflow"],
      ["stale_dl_capacity_selected"]
    )
  end

  test "contention-resolution review status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_review_statuses",
      {"contact_id", "dl_capacity_overflow"},
      "review_status",
      ["operator_review_required"],
      ["stale_review_status"]
    )
  end

  test "contention-resolution demand source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_downlink_demand_sources",
      {"contact_id", "dl_capacity_overflow"},
      "downlink_demand_sources",
      ["contention_resolution.required_downlink:dl_capacity_overflow"],
      ["stale_contention_resolution_demand_source"]
    )
  end

  test "contention-resolution completion source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_downlink_completion_sources",
      {"contact_id", "dl_capacity_overflow"},
      "downlink_completion_sources",
      ["contact_contention_resolution_report:recommendations"],
      ["stale_contention_resolution_completion_source"]
    )
  end

  test "contention-resolution feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_feedback_sources",
      {"contact_id", "dl_capacity_overflow"},
      "feedback_source",
      ["mission_state.source_contact_allocation_capacity_pack_summary"],
      ["stale_contention_resolution_feedback_source"]
    )
  end

  test "contention-resolution feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_feedback_scopes",
      {"contact_id", "dl_capacity_overflow"},
      "feedback_scope",
      ["contact_contention_resolution"],
      ["stale_contact_contention_resolution"]
    )
  end

  test "contention-resolution trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_trust_boundaries",
      {"contact_id", "dl_capacity_overflow"},
      "trust_boundary",
      ["mission_state_capacity_pack_summary"],
      ["stale_mission_state_capacity_pack_summary"]
    )
  end

  test "contention-resolution derivation reasons remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_derivation_reasons",
      {"contact_id", "dl_capacity_overflow"},
      "derivation_reasons",
      ["contact_contention_deferred", "deferred_by_reduced_station_capacity_pack"],
      ["stale_contention_resolution_derivation"]
    )
  end

  test "contact-contention risk type remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_risk_types",
      {"contact_id", "dl_contention_conflict"},
      ["type", "risk_type"],
      ["downlink_completion_gap"],
      ["stale_contact_contention_risk"]
    )
  end

  test "contact-contention contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_contact_ids",
      {"contact_id", "dl_contention_conflict"},
      "contact_id",
      ["dl_contention_conflict"],
      ["stale_dl_contention_conflict"]
    )
  end

  test "contact-contention scenario identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_scenario_ids",
      {"contact_id", "dl_contention_conflict"},
      "scenario_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contact-contention spacecraft identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_spacecraft_ids",
      {"contact_id", "dl_contention_conflict"},
      "spacecraft_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contact-contention ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_ground_station_ids",
      {"contact_id", "dl_contention_conflict"},
      "ground_station_id",
      ["equator_prime"],
      ["stale_equator_prime"]
    )
  end

  test "contact-contention source-activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_source_activity_ids",
      {"contact_id", "dl_contention_conflict"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_contention_conflict"],
      ["stale_dl_contention_conflict"]
    )
  end

  test "contact-contention source-window identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_source_window_ids",
      {"contact_id", "dl_contention_conflict"},
      ["source_window_id", "source_window_ids"],
      ["window_contention_conflict", "window_contention_primary"],
      ["stale_window_contention"]
    )
  end

  test "contact-contention required-contact demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_required_contact_values",
      {"contact_id", "dl_contention_conflict"},
      "required_contacts",
      [1],
      [2]
    )
  end

  test "contact-contention planned-contact demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_planned_contact_values",
      {"contact_id", "dl_contention_conflict"},
      "planned_contacts",
      [0],
      [1]
    )
  end

  test "contact-contention required-downlink demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_required_downlink_values_mb",
      {"contact_id", "dl_contention_conflict"},
      "required_downlink_mb",
      [39.0],
      [40.0]
    )
  end

  test "contact-contention planned-downlink demand remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_planned_downlink_values_mb",
      {"contact_id", "dl_contention_conflict"},
      "planned_downlink_mb",
      [0.0],
      [1.0]
    )
  end

  test "contact-contention start bound remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_start_values_s",
      {"contact_id", "dl_contention_conflict"},
      "starts_at_s",
      [1_580.0],
      [1_579.0]
    )
  end

  test "contact-contention end bound remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_end_values_s",
      {"contact_id", "dl_contention_conflict"},
      "ends_at_s",
      [1_640.0],
      [1_641.0]
    )
  end

  test "contact-contention group identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_group_ids",
      {"contact_id", "dl_contention_conflict"},
      "contention_group_id",
      ["station:equator_prime:contention:selected"],
      ["station:equator_prime:contention:stale"]
    )
  end

  test "contact-contention resource scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_resource_scopes",
      {"contact_id", "dl_contention_conflict"},
      "contention_resource_scope",
      ["ground_station"],
      ["spacecraft"]
    )
  end

  test "contact-contention contact set remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_contention_contact_ids",
      {"contact_id", "dl_contention_conflict"},
      ["contention_contact_ids"],
      ["dl_contention_primary", "dl_contention_conflict"],
      ["stale_dl_contention"]
    )
  end

  test "contact-contention required operator action remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_required_operator_actions",
      {"contact_id", "dl_contention_conflict"},
      "required_operator_action",
      ["review_contact_contention"],
      ["accept_contact_contention"]
    )
  end

  test "contact-contention approval status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_approval_statuses",
      {"contact_id", "dl_contention_conflict"},
      "approval_status",
      ["operator_review_required"],
      ["approved"]
    )
  end

  test "contact-contention operator-action reason remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_operator_action_reasons",
      {"contact_id", "dl_contention_conflict"},
      "operator_action_reason",
      ["same_station_overlapping_contact_windows"],
      ["stale_contention_reason"]
    )
  end

  test "contact-contention downlink-demand source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_downlink_demand_sources",
      {"contact_id", "dl_contention_conflict"},
      ["downlink_demand_sources"],
      ["contact_contention.required_downlink:dl_contention_conflict"],
      ["stale_contact_contention_demand"]
    )
  end

  test "contact-contention completion source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_downlink_completion_sources",
      {"contact_id", "dl_contention_conflict"},
      ["downlink_completion_sources"],
      ["contact_contention_report:conflict_groups"],
      ["stale_contact_contention_completion"]
    )
  end

  test "contact-contention feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_feedback_sources",
      {"contact_id", "dl_contention_conflict"},
      "feedback_source",
      ["mission_state.source_contact_contention_report.conflict_groups"],
      ["stale_contact_contention_feedback"]
    )
  end

  test "contact-contention feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_feedback_scopes",
      {"contact_id", "dl_contention_conflict"},
      "feedback_scope",
      ["contact_contention"],
      ["stale_contact_contention"]
    )
  end

  test "contact-contention trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_trust_boundaries",
      {"contact_id", "dl_contention_conflict"},
      "trust_boundary",
      ["mission_state_contact_contention_report"],
      ["stale_contact_contention_boundary"]
    )
  end

  test "contact-contention derivation reasons remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_pressure_derivation_reasons",
      {"contact_id", "dl_contention_conflict"},
      ["derivation_reasons"],
      [
        "contact_contention_conflict",
        "same_station_overlapping_contact_windows",
        "ground_station",
        "operator_review_required"
      ],
      ["stale_contact_contention_reason"]
    )
  end

  test "contact-filter risk type remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_risk_types",
      {"contact_id", "dl_contact_filter_suppressed"},
      ["type", "risk_type"],
      ["downlink_completion_gap"],
      ["stale_contact_filter_risk"]
    )
  end

  test "contact-filter contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_contact_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      "contact_id",
      ["dl_contact_filter_suppressed"],
      ["stale_dl_contact_filter_suppressed"]
    )
  end

  test "contact-filter scenario identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_scenario_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      "scenario_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contact-filter spacecraft identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_spacecraft_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      "spacecraft_id",
      ["leo_1"],
      ["stale_leo_1"]
    )
  end

  test "contact-filter ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_ground_station_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      "ground_station_id",
      ["goldstone"],
      ["stale_goldstone"]
    )
  end

  test "contact-filter source-activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_source_activity_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_contact_filter_suppressed"],
      ["stale_dl_contact_filter_suppressed"]
    )
  end

  test "contact-filter source-window identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_filter_pressure_source_window_ids",
      {"contact_id", "dl_contact_filter_suppressed"},
      "source_window_id",
      ["window_contact_filter_suppressed"],
      ["stale_window_contact_filter_suppressed"]
    )
  end
end
