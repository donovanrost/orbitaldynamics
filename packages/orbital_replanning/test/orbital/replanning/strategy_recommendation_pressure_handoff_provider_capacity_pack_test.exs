defmodule Orbital.Replanning.StrategyRecommendationPressureHandoffProviderCapacityPackTest do
  use Orbital.Replanning.StrategyRecommendationPressureHandoffCase, async: true

  @approval_boundary_context_contracts [
    {"identity", "approval_boundary_ids", "approval_boundary", ["command_execution"],
     ["stale_command_execution"]},
    {"status", "approval_boundary_statuses", "approval_boundary_status",
     ["operator_review_required"], ["stale_operator_review_required"]},
    {"reason", "approval_boundary_reasons", "approval_boundary_reason",
     ["command execution requires flight director approval"], ["stale_approval_reason"]},
    {"automation boundary", "automation_boundaries", "automation_boundary",
     ["no_command_execution"], ["stale_automation_boundary"]},
    {"execution boundary", "execution_boundaries", "execution_boundary",
     ["flight_director_approval"], ["stale_execution_boundary"]},
    {"import classification", "approval_boundary_import_classifications", "import_classification",
     ["review_only"], ["stale_import_classification"]},
    {"required operator action", "approval_boundary_required_operator_actions",
     "required_operator_action", ["review_approval_boundary"], ["stale_operator_action"]},
    {"required authority", "approval_boundary_required_authorities", "required_authority",
     ["flight_director"], ["stale_authority"]},
    {"policy bundle", "approval_boundary_policy_bundle_ids", "policy_bundle_id",
     ["flight_rules_v3"], ["stale_policy_bundle"]},
    {"rule identity", "approval_boundary_rule_ids", "rule_id",
     ["no_unapproved_command_execution"], ["stale_rule"]},
    {"feedback source", "approval_boundary_feedback_sources", "feedback_source",
     ["mission_state.source_approval_boundary_policy.rules"],
     ["mission_state.stale_approval_boundary_policy.rules"]},
    {"feedback scope", "approval_boundary_feedback_scopes", "feedback_scope",
     ["approval_boundary"], ["stale_approval_boundary"]},
    {"feedback key", "approval_boundary_feedback_keys", "feedback_key",
     ["no_unapproved_command_execution"], ["stale_feedback_key"]},
    {"trust boundary", "approval_boundary_trust_boundaries", "trust_boundary",
     ["mission_state_approval_boundary_policy"], ["stale_approval_boundary_policy"]}
  ]

  for {description, field, source_field, expected_value, stale_value} <-
        @approval_boundary_context_contracts do
    test "approval-boundary #{description} remains source exact across handoffs" do
      assert_risk_context_contract(
        artifact(),
        unquote(field),
        {"feedback_scope", "approval_boundary"},
        unquote(source_field),
        unquote(expected_value),
        unquote(stale_value)
      )
    end
  end

  test "provider request expiration risk context remains source exact across handoffs" do
    assert_risk_expiration_context_contract(
      artifact(),
      "provider_reservation_request_station_reservation_expiration_statuses",
      {"contact_id", "dl_provider_review"},
      "active"
    )
  end

  test "provider request contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_contact_ids",
      {"contact_id", "dl_provider_review"},
      "contact_id",
      ["dl_provider_review"],
      ["stale_dl_provider_review"]
    )
  end

  test "provider request source activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_source_activity_ids",
      {"contact_id", "dl_provider_review"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_provider_review"],
      ["stale_dl_provider_review"]
    )
  end

  test "provider request ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_ground_station_ids",
      {"contact_id", "dl_provider_review"},
      "ground_station_id",
      ["equator_prime"],
      ["stale_equator_prime"]
    )
  end

  test "provider request direction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_directions",
      {"contact_id", "dl_provider_review"},
      "direction",
      ["downlink"],
      ["uplink"]
    )
  end

  test "provider request reservation identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_station_reservation_ids",
      {"contact_id", "dl_provider_review"},
      "station_reservation_id",
      ["provider_reservation_review"],
      ["stale_provider_reservation_review"]
    )
  end

  test "provider request reservation owner remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_station_reserved_by",
      {"contact_id", "dl_provider_review"},
      "station_reserved_by",
      ["partner_calendar"],
      ["stale_partner_calendar"]
    )
  end

  test "provider request reservation status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_station_reservation_statuses",
      {"contact_id", "dl_provider_review"},
      "station_reservation_status",
      ["confirmed"],
      ["cancelled"]
    )
  end

  test "provider request reservation match remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_station_reservation_match_statuses",
      {"contact_id", "dl_provider_review"},
      "station_reservation_match_status",
      ["overlap"],
      ["matched"]
    )
  end

  test "provider request status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_statuses",
      {"contact_id", "dl_provider_review"},
      "provider_reservation_request_status",
      ["review_required"],
      ["request_ready"]
    )
  end

  test "provider request row scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_row_scopes",
      {"contact_id", "dl_provider_review"},
      "provider_reservation_row_scope",
      ["review"],
      ["request"]
    )
  end

  test "provider request required action remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_required_operator_actions",
      {"contact_id", "dl_provider_review"},
      "required_operator_action",
      ["review_provider_reservation_request"],
      ["submit_provider_reservation_request"]
    )
  end

  test "provider request assumptions remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_assumption_maps",
      {"contact_id", "dl_provider_review"},
      "assumptions",
      [
        %{
          "provider_reservation_execution" => "not_performed_by_strategy_branch",
          "schedule_mutation" => "not_performed_by_strategy_branch",
          "operator_authority" => "not_granted_by_strategy_branch"
        }
      ],
      [
        %{
          "provider_reservation_execution" => "performed_by_strategy_branch",
          "schedule_mutation" => "performed_by_strategy_branch",
          "operator_authority" => "granted_by_strategy_branch"
        }
      ]
    )
  end

  test "provider request feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_feedback_sources",
      {"contact_id", "dl_provider_review"},
      "feedback_source",
      ["mission_state.source_contact_allocation_provider_reservation_request_summary"],
      ["stale.source_contact_allocation_provider_reservation_request_summary"]
    )
  end

  test "provider request feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_feedback_scopes",
      {"contact_id", "dl_provider_review"},
      "feedback_scope",
      ["contact_allocation_provider_reservation_request"],
      ["stale_contact_allocation_provider_reservation_request"]
    )
  end

  test "provider request trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "provider_reservation_request_trust_boundaries",
      {"contact_id", "dl_provider_review"},
      "trust_boundary",
      ["mission_state_provider_reservation_request_summary"],
      ["stale_mission_state_provider_reservation_request_summary"]
    )
  end

  test "capacity-pack risk contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_contact_ids",
      {"contact_id", "dl_capacity_overflow"},
      "contact_id",
      ["dl_capacity_overflow"],
      ["stale_dl_capacity_overflow"]
    )
  end

  test "capacity-pack risk source activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_source_activity_ids",
      {"contact_id", "dl_capacity_overflow"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_capacity_overflow"],
      ["stale_dl_capacity_overflow"]
    )
  end

  test "capacity-pack risk ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_ground_station_ids",
      {"contact_id", "dl_capacity_overflow"},
      "ground_station_id",
      ["equator_prime"],
      ["stale_equator_prime"]
    )
  end

  test "capacity-pack risk group identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_group_ids",
      {"contact_id", "dl_capacity_overflow"},
      "capacity_pack_group_id",
      ["capacity_pack_equator_prime"],
      ["stale_capacity_pack_equator_prime"]
    )
  end

  test "capacity-pack risk status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_statuses",
      {"contact_id", "dl_capacity_overflow"},
      "capacity_pack_status",
      ["deferred_by_reduced_station_capacity_pack"],
      ["stale_capacity_pack_status"]
    )
  end

  test "capacity-pack risk capacity fraction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_capacity_fraction_values",
      {"contact_id", "dl_capacity_overflow"},
      "capacity_pack_capacity_fraction",
      [0.5],
      [0.75]
    )
  end

  test "capacity-pack risk used fraction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_used_fraction_values",
      {"contact_id", "dl_capacity_overflow"},
      "capacity_pack_used_fraction",
      [0.5],
      [0.75]
    )
  end

  test "capacity-pack risk unused fraction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_unused_fraction_values",
      {"contact_id", "dl_capacity_overflow"},
      "capacity_pack_unused_fraction",
      [0.0],
      [0.25]
    )
  end

  test "capacity-pack risk required fraction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_required_capacity_fraction_values",
      {"contact_id", "dl_capacity_overflow"},
      "required_capacity_fraction",
      [0.25],
      [0.5]
    )
  end

  test "capacity-pack risk required-fraction source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_required_capacity_fraction_sources",
      {"contact_id", "dl_capacity_overflow"},
      "required_capacity_fraction_source",
      ["contact_required_capacity_fraction"],
      ["stale_required_capacity_fraction_source"]
    )
  end

  test "capacity-pack risk derivation reasons remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_derivation_reasons",
      {"contact_id", "dl_capacity_overflow"},
      "derivation_reasons",
      ["contact_contention_deferred", "deferred_by_reduced_station_capacity_pack"],
      ["stale_capacity_pack_derivation"]
    )
  end

  test "capacity-pack risk feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_feedback_sources",
      {"contact_id", "dl_capacity_overflow"},
      "feedback_source",
      ["mission_state.source_contact_allocation_capacity_pack_summary"],
      ["stale_capacity_pack_feedback_source"]
    )
  end

  test "capacity-pack risk feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_feedback_scopes",
      {"contact_id", "dl_capacity_overflow"},
      "feedback_scope",
      ["contact_contention_resolution"],
      ["stale_contact_contention_resolution"]
    )
  end

  test "capacity-pack risk trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "capacity_pack_risk_trust_boundaries",
      {"contact_id", "dl_capacity_overflow"},
      "trust_boundary",
      ["mission_state_capacity_pack_summary"],
      ["stale_mission_state_capacity_pack_summary"]
    )
  end

  test "contention-resolution risk type remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_risk_types",
      {"contact_id", "dl_capacity_overflow"},
      ["type", "risk_type"],
      ["downlink_completion_gap"],
      ["stale_contention_resolution_risk"]
    )
  end

  test "contention-resolution contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "contact_contention_resolution_pressure_contact_ids",
      {"contact_id", "dl_capacity_overflow"},
      "contact_id",
      ["dl_capacity_overflow"],
      ["stale_dl_capacity_overflow"]
    )
  end
end
