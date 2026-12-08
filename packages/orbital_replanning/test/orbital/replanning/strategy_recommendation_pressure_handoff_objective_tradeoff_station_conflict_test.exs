defmodule Orbital.Replanning.StrategyRecommendationPressureHandoffObjectiveTradeoffStationConflictTest do
  use Orbital.Replanning.StrategyRecommendationPressureHandoffCase, async: true

  test "objective-tradeoff instrument identities remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_instrument_ids",
      {"feedback_scope", "objective_tradeoff"},
      ["instrument_id", "instrument_ids"],
      ["instrument_tradeoff_alpha", "instrument_tradeoff_beta"],
      ["stale_instrument_tradeoff"]
    )
  end

  test "objective-tradeoff start timing remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_start_values_s",
      {"feedback_scope", "objective_tradeoff"},
      "starts_at_s",
      [1_460.0],
      [1_461.0]
    )
  end

  test "objective-tradeoff end timing remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_end_values_s",
      {"feedback_scope", "objective_tradeoff"},
      "ends_at_s",
      [1_580.0],
      [1_581.0]
    )
  end

  test "objective-tradeoff required contacts remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_required_contact_values",
      {"feedback_scope", "objective_tradeoff"},
      "required_contacts",
      [2],
      [3]
    )
  end

  test "objective-tradeoff planned contacts remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_planned_contact_values",
      {"feedback_scope", "objective_tradeoff"},
      "planned_contacts",
      [1],
      [2]
    )
  end

  test "objective-tradeoff required downlink remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_required_downlink_values_mb",
      {"feedback_scope", "objective_tradeoff"},
      "required_downlink_mb",
      [90.0],
      [91.0]
    )
  end

  test "objective-tradeoff planned downlink remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_planned_downlink_values_mb",
      {"feedback_scope", "objective_tradeoff"},
      "planned_downlink_mb",
      [45.0],
      [46.0]
    )
  end

  test "objective-tradeoff maximum latency remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_max_latency_values_s",
      {"feedback_scope", "objective_tradeoff"},
      "max_latency_s",
      [240.0],
      [241.0]
    )
  end

  test "objective-tradeoff planned latency remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_planned_latency_values_s",
      {"feedback_scope", "objective_tradeoff"},
      "planned_latency_s",
      [390.0],
      [391.0]
    )
  end

  test "objective-tradeoff source activity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_source_activity_ids",
      {"feedback_scope", "objective_tradeoff"},
      ["source_activity_id", "source_activity_ids"],
      ["obs_tradeoff_source", "dl_tradeoff_selected"],
      ["stale_tradeoff_source"]
    )
  end

  test "objective-tradeoff score remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_score_values",
      {"feedback_scope", "objective_tradeoff"},
      "score",
      [7.25],
      [7.5]
    )
  end

  test "objective-tradeoff score delta remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_score_delta_from_selected_values",
      {"feedback_scope", "objective_tradeoff"},
      "score_delta_from_selected",
      [-2.75],
      [-2.5]
    )
  end

  test "objective-tradeoff score terms remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_score_term_maps",
      {"feedback_scope", "objective_tradeoff"},
      "score_terms",
      [%{"collection_latency_gap_s" => 150.0, "downlink_shortfall_mb" => 45.0}],
      [%{"collection_latency_gap_s" => 151.0, "downlink_shortfall_mb" => 45.0}]
    )
  end

  test "objective-tradeoff required observations remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_required_observation_values",
      {"feedback_scope", "objective_tradeoff"},
      "required_observations",
      [2],
      [3]
    )
  end

  test "objective-tradeoff planned observations remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_planned_observation_values",
      {"feedback_scope", "objective_tradeoff"},
      "planned_observations",
      [1],
      [2]
    )
  end

  test "objective-tradeoff priority remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_priorities",
      {"feedback_scope", "objective_tradeoff"},
      "priority",
      [24.0],
      [25.0]
    )
  end

  test "objective-tradeoff latitude remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_latitude_values_deg",
      {"feedback_scope", "objective_tradeoff"},
      "latitude_deg",
      [34.1],
      [34.2]
    )
  end

  test "objective-tradeoff longitude remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_longitude_values_deg",
      {"feedback_scope", "objective_tradeoff"},
      "longitude_deg",
      [-118.2],
      [-118.1]
    )
  end

  test "objective-tradeoff minimum elevation remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_minimum_elevation_values_deg",
      {"feedback_scope", "objective_tradeoff"},
      "minimum_elevation_deg",
      [15.0],
      [16.0]
    )
  end

  test "objective-tradeoff feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_feedback_sources",
      {"feedback_scope", "objective_tradeoff"},
      "feedback_source",
      ["mission_state.source_objective_tradeoff_report.tradeoffs"],
      ["stale_objective_tradeoff_source"]
    )
  end

  test "objective-tradeoff feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_feedback_scopes",
      {"feedback_scope", "objective_tradeoff"},
      "feedback_scope",
      ["objective_tradeoff"],
      ["stale_objective_tradeoff_scope"]
    )
  end

  test "objective-tradeoff trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_trust_boundaries",
      {"feedback_scope", "objective_tradeoff"},
      "trust_boundary",
      ["mission_state_objective_tradeoff_report"],
      ["stale_objective_tradeoff_boundary"]
    )
  end

  test "objective-tradeoff derivation reasons remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "objective_tradeoff_pressure_derivation_reasons",
      {"feedback_scope", "objective_tradeoff"},
      ["derivation_reasons"],
      [
        "objective_tradeoff_downlink_gap",
        "collection_latency_gap",
        "objective_tradeoff_latency_gap",
        "objective_tradeoff_unselected"
      ],
      ["stale_objective_tradeoff_derivation"]
    )
  end

  test "station conflict expiration risk context remains source exact across handoffs" do
    assert_risk_expiration_context_contract(
      artifact(),
      "station_reservation_conflict_expiration_statuses",
      {"contact_id", "dl_reservation_conflict"},
      "active"
    )
  end

  test "station conflict contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_contact_ids",
      {"contact_id", "dl_reservation_conflict"},
      "contact_id",
      ["dl_reservation_conflict"],
      ["stale_dl_reservation_conflict"]
    )
  end

  test "station conflict source activity identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_source_activity_ids",
      {"contact_id", "dl_reservation_conflict"},
      ["source_activity_id", "source_activity_ids"],
      ["dl_reservation_conflict"],
      ["stale_dl_reservation_conflict"]
    )
  end

  test "station conflict ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_ground_station_ids",
      {"contact_id", "dl_reservation_conflict"},
      "ground_station_id",
      ["equator_prime"],
      ["stale_equator_prime"]
    )
  end

  test "station conflict reservation identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_reservation_ids",
      {"contact_id", "dl_reservation_conflict"},
      "station_reservation_id",
      ["reservation_conflict_1"],
      ["stale_reservation_conflict_1"]
    )
  end

  test "station conflict reservation owner remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_reserved_by",
      {"contact_id", "dl_reservation_conflict"},
      "station_reserved_by",
      ["ops_team_b"],
      ["stale_ops_team_b"]
    )
  end

  test "station conflict reservation status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_statuses",
      {"contact_id", "dl_reservation_conflict"},
      "station_reservation_status",
      ["confirmed"],
      ["cancelled"]
    )
  end

  test "station conflict match status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_match_statuses",
      {"contact_id", "dl_reservation_conflict"},
      "station_reservation_match_status",
      ["overlap"],
      ["matched"]
    )
  end

  test "station conflict reservation deadline remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_expires_at_values_s",
      {"contact_id", "dl_reservation_conflict"},
      "station_reservation_expires_at_s",
      [360.0],
      [361.0]
    )
  end

  test "station conflict derivation reason remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_derivation_reasons",
      {"contact_id", "dl_reservation_conflict"},
      "derivation_reasons",
      ["contact_allocation_reservation_conflict"],
      ["stale_contact_allocation_reservation_conflict"]
    )
  end

  test "station conflict feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_feedback_sources",
      {"contact_id", "dl_reservation_conflict"},
      "feedback_source",
      ["mission_state.source_contact_allocation_reservation_conflict_summary"],
      ["stale.source_contact_allocation_reservation_conflict_summary"]
    )
  end

  test "station conflict feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_feedback_scopes",
      {"contact_id", "dl_reservation_conflict"},
      "feedback_scope",
      ["contact_allocation"],
      ["stale_contact_allocation"]
    )
  end

  test "station conflict trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_conflict_trust_boundaries",
      {"contact_id", "dl_reservation_conflict"},
      "trust_boundary",
      ["mission_state_reservation_conflict_summary"],
      ["stale_mission_state_reservation_conflict_summary"]
    )
  end

  test "station hold expiration risk context remains source exact across handoffs" do
    assert_risk_expiration_context_contract(
      artifact(),
      "station_reservation_hold_expiration_statuses",
      {"contact_id", "dl_hold_import_review"},
      "active"
    )
  end

  test "station hold identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_ids",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_ids",
      ["reservation_hold_active", "reservation_hold_missing"],
      ["stale_reservation_hold_active"]
    )
  end

  test "station hold identity routing by import status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_ids_by_import_status",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_ids_by_import_status",
      [
        %{
          "review_required_before_import" => [
            "reservation_hold_active",
            "reservation_hold_missing"
          ]
        }
      ],
      [%{"review_required_before_import" => ["stale_reservation_hold"]}]
    )
  end

  test "station hold identity routing by required action remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_ids_by_required_import_action",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_ids_by_required_import_action",
      [
        %{
          "review_station_provider_contention" => ["reservation_hold_missing"],
          "review_station_reservation_overlap" => ["reservation_hold_active"]
        }
      ],
      [%{"review_station_provider_contention" => ["stale_reservation_hold"]}]
    )
  end

  test "station hold identity routing by direction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_ids_by_direction",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_ids_by_direction",
      [
        %{
          "downlink" => ["reservation_hold_active"],
          "uplink" => ["reservation_hold_missing"]
        }
      ],
      [%{"downlink" => ["stale_reservation_hold"]}]
    )
  end

  test "station hold identity routing by direction and station remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_ids_by_direction_and_ground_station_id",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_ids_by_direction_and_ground_station_id",
      [
        %{
          "downlink:equator_prime" => ["reservation_hold_active"],
          "uplink:equator_prime" => ["reservation_hold_missing"]
        }
      ],
      [%{"downlink:equator_prime" => ["stale_reservation_hold"]}]
    )
  end

  test "station hold contact identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_contact_ids",
      {"contact_id", "dl_hold_import_review"},
      "contact_id",
      ["dl_hold_import_review"],
      ["stale_dl_hold_import_review"]
    )
  end

  test "station hold contact routing by import status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_contact_ids_by_import_status",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_contact_ids_by_import_status",
      [%{"review_required_before_import" => ["dl_hold_import_review"]}],
      [%{"review_required_before_import" => ["stale_hold_contact"]}]
    )
  end

  test "station hold contact routing by expiration status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_contact_ids_by_expiration_status",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_contact_ids_by_expiration_status",
      [%{"active" => ["dl_hold_import_review"]}],
      [%{"active" => ["stale_hold_contact"]}]
    )
  end

  test "station hold contact routing by direction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_contact_ids_by_direction",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_contact_ids_by_direction",
      [%{"downlink" => ["dl_hold_import_review"]}],
      [%{"downlink" => ["stale_hold_contact"]}]
    )
  end

  test "station hold contact routing by direction and station remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_contact_ids_by_direction_and_ground_station_id",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_contact_ids_by_direction_and_ground_station_id",
      [%{"downlink:equator_prime" => ["dl_hold_import_review"]}],
      [%{"downlink:equator_prime" => ["stale_hold_contact"]}]
    )
  end

  test "station hold counts by import status remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_status_count_maps",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_status_counts",
      [%{"review_required_before_import" => 2}],
      [%{"review_required_before_import" => 3}]
    )
  end

  test "station hold counts by required action remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_required_import_action_count_maps",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_required_import_action_counts",
      [
        %{
          "review_station_provider_contention" => 1,
          "review_station_reservation_overlap" => 1
        }
      ],
      [%{"review_station_provider_contention" => 2}]
    )
  end

  test "station hold import execution boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_execution_boundaries",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_execution_boundary",
      ["artifact_only_no_provider_or_scheduler_writes"],
      ["provider_and_scheduler_writes_allowed"]
    )
  end

  test "station hold provider-write boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_provider_write_values",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_provider_write",
      ["not_performed_by_summary"],
      ["performed_by_summary"]
    )
  end

  test "station hold Cadence-write boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_scheduler_write_values",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_scheduler_write",
      ["not_performed_by_summary"],
      ["performed_by_summary"]
    )
  end

  test "station hold reservation-acceptance boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_reservation_acceptance_values",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_reservation_acceptance",
      ["not_performed_by_summary"],
      ["performed_by_summary"]
    )
  end

  test "station hold feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_feedback_sources",
      {"contact_id", "dl_hold_import_review"},
      "feedback_source",
      ["mission_state.source_station_reservation_hold_import_readiness_summary"],
      ["mission_state.stale_station_reservation_hold_import_readiness_summary"]
    )
  end
end
