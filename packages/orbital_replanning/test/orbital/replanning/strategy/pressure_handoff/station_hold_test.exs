defmodule Orbital.Replanning.Strategy.PressureHandoff.StationHoldTest do
  use Orbital.Replanning.Strategy.PressureHandoff.Case, async: true

  test "station hold feedback scope remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_feedback_scopes",
      {"contact_id", "dl_hold_import_review"},
      "feedback_scope",
      ["station_reservation_hold_import_readiness"],
      ["stale_station_reservation_hold_import_readiness"]
    )
  end

  test "station hold trust boundary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_trust_boundaries",
      {"contact_id", "dl_hold_import_review"},
      "trust_boundary",
      ["mission_state_station_reservation_hold_import_readiness_summary"],
      ["mission_state_stale_station_reservation_hold_import_readiness_summary"]
    )
  end

  test "station hold source summary remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "source_station_reservation_hold_import_readiness_summaries",
      {"contact_id", "dl_hold_import_review"},
      "source_station_reservation_hold_import_readiness_summary",
      [
        %{
          "model" => "artifact_only_station_reservation_hold_import_readiness_summary",
          "source_artifact_type" => "station_reservation_report.v2",
          "source" => "station_calendar_report.reservation_evidence",
          "reservation_hold_count" => 2,
          "import_readiness_status" => "review_required",
          "import_classification" => "review_only"
        }
      ],
      [
        %{
          "model" => "artifact_only_station_reservation_hold_import_readiness_summary",
          "source_artifact_type" => "station_reservation_report.v2",
          "source" => "stale_station_calendar_report.reservation_evidence",
          "reservation_hold_count" => 2,
          "import_readiness_status" => "review_required",
          "import_classification" => "review_only"
        }
      ]
    )
  end

  test "station hold summary model remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_readiness_summary_models",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_readiness_summary_model",
      ["artifact_only_station_reservation_hold_import_readiness_summary"],
      ["stale_station_reservation_hold_import_readiness_summary"]
    )
  end

  test "station hold summary source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_readiness_sources",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_readiness_source",
      ["station_calendar_report.reservation_evidence"],
      ["stale_station_calendar_report.reservation_evidence"]
    )
  end

  test "station hold summary source artifact type remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_readiness_source_artifact_types",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_readiness_source_artifact_type",
      ["station_reservation_report.v2"],
      ["stale_station_reservation_report.v1"]
    )
  end

  test "station hold import status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_statuses",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_status",
      ["review_required_before_import"],
      ["ready_for_import"]
    )
  end

  test "station hold readiness status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_readiness_statuses",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_readiness_status",
      ["review_required"],
      ["ready"]
    )
  end

  test "station hold import classification remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_import_classifications",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_import_classification",
      ["review_only"],
      ["auto_import"]
    )
  end

  test "station hold count remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_reservation_hold_count_values",
      {"contact_id", "dl_hold_import_review"},
      "station_reservation_hold_count",
      [2],
      [3]
    )
  end

  test "station calendar expiration risk context remains source exact across handoffs" do
    assert_risk_expiration_context_contract(
      artifact(),
      "station_calendar_pressure_station_reservation_expiration_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "active"
    )
  end

  test "station calendar reservation deadlines remain source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_reservation_expires_at_values_s",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_reservation_expires_at_s",
      [1_260.0],
      [0.0]
    )
  end

  test "station calendar reservation identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_reservation_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_reservation_id",
      ["reservation_calendar_selected"],
      ["reservation_calendar_stale"]
    )
  end

  test "station calendar reservation ownership remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_reserved_by",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_reserved_by",
      ["partner_team"],
      ["stale_partner_team"]
    )
  end

  test "station calendar reservation status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_reservation_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_reservation_status",
      ["confirmed"],
      ["stale_status"]
    )
  end

  test "station calendar reservation match status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_reservation_match_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_reservation_match_status",
      ["overlap"],
      ["stale_match_status"]
    )
  end

  test "station calendar entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_entry_id",
      ["calendar_selected_reserved"],
      ["stale_calendar_entry"]
    )
  end

  test "station calendar provider identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_provider_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_provider_id",
      ["partner_calendar"],
      ["stale_provider"]
    )
  end

  test "station calendar provider entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_provider_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_provider_entry_id",
      ["partner_entry_calendar_selected"],
      ["stale_provider_entry"]
    )
  end

  test "station calendar direction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_directions",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_directions",
      ["downlink"],
      ["uplink"]
    )
  end

  test "station calendar status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_status",
      ["reserved"],
      ["maintenance"]
    )
  end

  test "station calendar availability remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_availabilities",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_availability",
      ["reserved"],
      ["unavailable"]
    )
  end

  test "station calendar contention status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_contention_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_contention_status",
      ["reserved_overlap"],
      ["available"]
    )
  end

  test "station calendar overlap count remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_overlap_count_values",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_overlap_count",
      [2],
      [99]
    )
  end

  test "station calendar overlap entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_overlap_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_overlap_entry_ids",
      ["calendar_selected_reserved", "calendar_selected_maintenance"],
      ["calendar_selected_reserved", "calendar_stale_maintenance"]
    )
  end

  test "station calendar overlap availability remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_overlap_availabilities",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_overlap_availabilities",
      ["reserved", "maintenance"],
      ["reserved", "available"]
    )
  end

  test "station calendar entry ambiguity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_entry_ambiguous_values",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_entry_ambiguous",
      [true],
      [false]
    )
  end

  test "station calendar ambiguous entry count remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_ambiguous_entry_count_values",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_ambiguous_entry_count",
      [2],
      [99]
    )
  end

  test "station calendar ambiguous entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_ambiguous_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_ambiguous_entry_ids",
      ["calendar_selected_reserved", "calendar_selected_backup"],
      ["calendar_selected_reserved", "calendar_stale_backup"]
    )
  end

  test "station calendar reservation overlap count remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_reservation_overlap_count_values",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_reservation_overlap_count",
      [1],
      [99]
    )
  end

  test "calendar-scoped reservation identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_reservation_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_reservation_ids",
      ["reservation_calendar_selected"],
      ["reservation_calendar_stale"]
    )
  end

  test "calendar-scoped reservation ownership remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_reserved_by",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_reserved_by",
      ["partner_team"],
      ["stale_team"]
    )
  end

  test "calendar-scoped reservation status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_reservation_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_reservation_statuses",
      ["confirmed"],
      ["cancelled"]
    )
  end

  test "station calendar trust-boundary status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_station_calendar_trust_boundary_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "station_calendar_trust_boundary_status",
      ["declared"],
      ["undeclared"]
    )
  end

  test "provider calendar contention group remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_group_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_group_id",
      ["provider_contention_selected"],
      ["provider_contention_stale"]
    )
  end

  test "provider calendar contention status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_status",
      ["review_required"],
      ["resolved"]
    )
  end

  test "provider calendar contention entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_entry_ids",
      ["calendar_selected_reserved", "calendar_selected_maintenance"],
      ["calendar_selected_reserved", "calendar_stale_maintenance"]
    )
  end

  test "provider calendar contention provider identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_provider_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_provider_ids",
      ["partner_calendar"],
      ["stale_partner_calendar"]
    )
  end

  test "provider calendar contention provider-entry identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_provider_entry_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_provider_entry_ids",
      ["partner_entry_calendar_selected", "partner_entry_calendar_maintenance"],
      ["partner_entry_calendar_selected", "stale_partner_entry_calendar_maintenance"]
    )
  end

  test "provider calendar contention availability remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_availabilities",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_availabilities",
      ["reserved", "maintenance"],
      ["reserved", "unavailable"]
    )
  end

  test "provider calendar contention direction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_directions",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_directions",
      ["downlink"],
      ["uplink"]
    )
  end

  test "provider calendar contention reservation identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_reservation_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_reservation_ids",
      ["reservation_calendar_selected"],
      ["reservation_calendar_stale"]
    )
  end

  test "provider calendar contention reservation owner remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_reserved_by",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_reserved_by",
      ["partner_team"],
      ["stale_partner_team"]
    )
  end

  test "provider calendar contention reservation status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_reservation_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_reservation_statuses",
      ["confirmed"],
      ["pending"]
    )
  end

  test "provider calendar contention trust-boundary status remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_trust_boundary_statuses",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_trust_boundary_statuses",
      ["declared"],
      ["inferred"]
    )
  end

  test "provider calendar contention overlap pair remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_provider_calendar_contention_overlap_pairs",
      {"station_reservation_id", "reservation_calendar_selected"},
      "provider_calendar_contention_overlap_pairs",
      [
        %{
          "left_entry_id" => "calendar_selected_reserved",
          "right_entry_id" => "calendar_selected_maintenance",
          "overlap_starts_at_s" => 1_170.0,
          "overlap_ends_at_s" => 1_230.0,
          "overlap_duration_s" => 60.0
        }
      ],
      [
        %{
          "left_entry_id" => "calendar_selected_reserved",
          "right_entry_id" => "calendar_stale_maintenance",
          "overlap_starts_at_s" => 1_170.0,
          "overlap_ends_at_s" => 1_230.0,
          "overlap_duration_s" => 60.0
        }
      ]
    )
  end

  test "station calendar ground-station identity remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_ground_station_ids",
      {"station_reservation_id", "reservation_calendar_selected"},
      "ground_station_id",
      ["canberra"],
      ["stale_canberra"]
    )
  end

  test "station calendar start timing remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_start_values_s",
      {"station_reservation_id", "reservation_calendar_selected"},
      "starts_at_s",
      [1_170.0],
      [1_171.0]
    )
  end

  test "station calendar end timing remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_end_values_s",
      {"station_reservation_id", "reservation_calendar_selected"},
      "ends_at_s",
      [1_230.0],
      [1_231.0]
    )
  end

  test "station calendar capacity fraction remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_capacity_fraction_values",
      {"station_reservation_id", "reservation_calendar_selected"},
      "capacity_fraction",
      [0.4],
      [0.6]
    )
  end

  test "station calendar risk type remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_risk_types",
      {"station_reservation_id", "reservation_calendar_selected"},
      "type",
      ["ground_station_reserved"],
      ["ground_station_outage"],
      :drop_risk
    )
  end

  test "station calendar required action remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_required_operator_actions",
      {"station_reservation_id", "reservation_calendar_selected"},
      "required_operator_action",
      ["review_station_calendar"],
      ["review_stale_station_calendar"]
    )
  end

  test "station calendar feedback source remains source exact across handoffs" do
    assert_risk_context_contract(
      artifact(),
      "station_calendar_pressure_feedback_sources",
      {"station_reservation_id", "reservation_calendar_selected"},
      "feedback_source",
      ["mission_state.source_station_calendar_report.affected_contacts"],
      ["mission_state.stale_station_calendar_report.affected_contacts"]
    )
  end
end
