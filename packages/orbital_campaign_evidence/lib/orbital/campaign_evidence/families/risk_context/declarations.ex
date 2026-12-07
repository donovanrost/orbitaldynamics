defmodule Orbital.CampaignEvidence.Families.RiskContext.Declarations do
  @moduledoc """
  The risk-context declarations of the non-timeline families, as one table: which risk rows belong
  to the family (`match`) and which of their values a recommendation collects (`fields`; a bare
  name comes from `RiskContext.Vocabulary`). The timeline families are in
  `RiskContext.Declarations.Timeline`. The engine is `Orbital.Lineage.Context`; the registry that
  reads the tables is `Orbital.CampaignEvidence.Families.RiskContext`.
  """

  @declarations [
    approval_boundary: %{
      prefix: "",
      match: [
        %{"feedback_scope" => "approval_boundary"},
        %{"type" => "approval_boundary_pressure"}
      ],
      fields: [
        {"approval_boundary_ids", "approval_boundary"},
        {"approval_boundary_statuses", "approval_boundary_status"},
        {"approval_boundary_reasons", "approval_boundary_reason"},
        {"automation_boundaries", "automation_boundary"},
        {"execution_boundaries", "execution_boundary"},
        {"approval_boundary_import_classifications", "import_classification"},
        {"approval_boundary_required_operator_actions", "required_operator_action"},
        {"approval_boundary_required_authorities", "required_authority"},
        {"approval_boundary_policy_bundle_ids", "policy_bundle_id"},
        {"approval_boundary_rule_ids", "rule_id"},
        {"approval_boundary_feedback_sources", "feedback_source"},
        {"approval_boundary_feedback_scopes", "feedback_scope"},
        {"approval_boundary_feedback_keys", "feedback_key"},
        {"approval_boundary_trust_boundaries", "trust_boundary"}
      ]
    },
    capacity_pack: %{
      prefix: "capacity_pack_risk_",
      match: [
        %{"feedback_scope" => "contact_contention_resolution"},
        %{"capacity_pack_group_id" => :present}
      ],
      fields:
        ~w(contact_ids source_activity_ids ground_station_ids group_ids statuses) ++
          [
            {"capacity_fraction_values", "capacity_pack_capacity_fraction"},
            {"used_fraction_values", "capacity_pack_used_fraction"},
            {"unused_fraction_values", "capacity_pack_unused_fraction"},
            {"required_capacity_fraction_values", "required_capacity_fraction"},
            {"required_capacity_fraction_sources", "required_capacity_fraction_source"}
          ] ++ ~w(derivation_reasons feedback_sources feedback_scopes trust_boundaries)
    },
    contact_allocation: %{
      prefix: "contact_allocation_pressure_",
      match: %{"feedback_scope" => "contact_allocation"},
      fields:
        ~w(risk_types contact_ids scenario_ids spacecraft_ids ground_station_ids source_activity_ids source_window_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s realized_statuses contact_results) ++
          [
            {"allocation_statuses", "allocation_status"},
            {"effective_allocation_statuses", "effective_allocation_status"},
            {"allocation_reasons", "allocation_reason"}
          ] ++
          ~w(review_statuses approval_statuses policy_classifications policy_bundle_ids station_reservation_ids station_reserved_by station_reservation_statuses station_reservation_match_statuses station_calendar_entry_ids station_calendar_entry_statuses station_calendar_directions downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    contact_contention: %{
      prefix: "contact_contention_pressure_",
      match: %{"feedback_scope" => "contact_contention"},
      fields:
        ~w(risk_types contact_ids scenario_ids spacecraft_ids ground_station_ids source_activity_ids) ++
          [{"source_window_ids", ["source_window_id", "source_window_ids"]}] ++
          ~w(required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s) ++
          [
            {"group_ids", "contention_group_id"},
            {"resource_scopes", "contention_resource_scope"},
            {"contention_contact_ids", ["contention_contact_ids"]}
          ] ++
          ~w(required_operator_actions approval_statuses operator_action_reasons downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    contact_contention_resolution: %{
      prefix: "contact_contention_resolution_pressure_",
      match: %{"feedback_scope" => "contact_contention_resolution"},
      fields:
        ~w(risk_types contact_ids) ++
          [{"selected_contact_ids", "selected_contact_id"}] ++
          ~w(scenario_ids spacecraft_ids ground_station_ids source_activity_ids source_window_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s) ++
          [
            {"selected_priority_sources", "selected_priority_source"},
            {"selection_reasons", "selection_reason"},
            {"resolution_selection_rules", "resolution_selection_rule"},
            {"priority_override_count_values", "resolution_priority_override_count"},
            {"priority_override_contact_ids", ["resolution_priority_override_contact_ids"]}
          ] ++
          ~w(review_statuses downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    contact_filter: %{
      prefix: "contact_filter_pressure_",
      match: %{"feedback_scope" => "contact_filter"},
      fields:
        ~w(risk_types contact_ids scenario_ids spacecraft_ids ground_station_ids source_activity_ids source_window_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s suppressed_reasons review_statuses station_reservation_ids station_reserved_by station_reservation_statuses station_reservation_match_statuses station_calendar_entry_ids station_calendar_entry_statuses downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    contact_intent: %{
      prefix: "contact_intent_pressure_",
      match: %{
        ["type", "risk_type"] => "downlink_completion_gap",
        "feedback_scope" => "contact_intent"
      },
      fields:
        ~w(risk_types contact_ids source_activity_ids ground_station_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s source_window_ids timeline_ids approval_statuses required_operator_actions) ++
          [
            {"scheduler_handoff_statuses", "scheduler_handoff_status"},
            {"invalid_scheduler_handoff_values", "invalid_scheduler_handoff"},
            {"invalid_scheduler_handoff_reasons", "invalid_scheduler_handoff_reason"}
          ] ++
          ~w(invalid_activity_input_values invalid_activity_input_reasons) ++
          [{"gate_statuses", "contact_intent_gate_status"}] ++
          ~w(policy_classifications policy_bundle_ids station_availabilities station_contention_statuses station_calendar_entry_ids station_calendar_provider_ids station_calendar_provider_entry_ids station_calendar_directions station_calendar_statuses station_calendar_trust_boundary_statuses station_reservation_ids station_reserved_by station_reservation_statuses station_reservation_match_statuses feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    execution_success_feedback: %{
      prefix: "execution_success_feedback_",
      match: %{
        ["type", "risk_type"] => {:in, ["command_success_rate_low", "maneuver_success_rate_low"]}
      },
      fields:
        ~w(risk_types activity_ids scenario_ids timeline_ids source_activity_ids replacement_activity_ids) ++
          [
            {"command_success_factor_values", "command_success_factor"},
            {"maneuver_success_factor_values", "maneuver_success_factor"},
            {"command_results", "command_result"},
            {"maneuver_results", "maneuver_result"}
          ] ++
          ~w(realized_statuses ground_station_ids planned_ground_station_ids realized_ground_station_ids ground_station_match_statuses directions planned_directions realized_directions direction_match_statuses source_window_ids planned_source_window_ids realized_source_window_ids source_window_match_statuses) ++
          [{"command_identity_mismatch_fields", ["command_identity_mismatch_fields"]}] ++
          ~w(start_values_s end_values_s changed_fields status_transition_maps transition_types transition_categories transition_reasons required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    freshness: %{
      prefix: "refresh_freshness_",
      match: [
        %{"feedback_scope" => "refresh_freshness"},
        %{"type" => "refresh_freshness_pressure"}
      ],
      fields:
        [
          {"statuses", "freshness_status"},
          {"state_quality_statuses", "state_quality_status"},
          {"accepted_snapshot_age_values_s", "accepted_snapshot_age_s"},
          {"horizon_start_offset_values_s", "horizon_start_offset_s"},
          {"max_snapshot_age_values_s", "max_snapshot_age_s"},
          {"max_horizon_start_offset_values_s", "max_horizon_start_offset_s"},
          {"stale_reason_ids", ["stale_reasons"]},
          {"unknown_reason_ids", ["unknown_reasons"]}
        ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries)
    },
    link_capacity: %{
      prefix: "link_capacity_pressure_",
      match: %{
        ["type", "risk_type"] => "downlink_completion_gap",
        "feedback_scope" => "link_capacity"
      },
      fields:
        ~w(risk_types ground_station_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s) ++
          [
            {"source_activity_ids", ["source_activity_ids"]},
            {"source_window_ids", ["source_window_id", "source_window_ids"]},
            {"selected_capacity_adjusted_throughput_values_mb",
             "selected_capacity_adjusted_throughput_mb"},
            {"selected_downlink_shortfall_values_mb", "selected_downlink_shortfall_mb"}
          ] ++
          ~w(actual_throughput_values_mb) ++
          [
            {"actual_downlink_completion_ratio_values", "actual_downlink_completion_ratio"},
            {"actual_downlink_shortfall_values_mb", "actual_downlink_shortfall_mb"},
            {"downlink_requirement_statuses", "downlink_requirement_status"},
            {"actual_downlink_requirement_statuses", "actual_downlink_requirement_status"}
          ] ++
          ~w(downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    maneuver_execution_uncertainty: %{
      prefix: "maneuver_execution_uncertainty_",
      match: [
        %{
          ["type", "risk_type"] =>
            {:in,
             ["maneuver_execution_uncertainty_high", "maneuver_execution_uncertainty_missing"]}
        },
        %{"feedback_scope" => "maneuver_execution_uncertainty"}
      ],
      fields:
        ~w(risk_types activity_ids timeline_ids) ++
          [{"maneuver_ids", "maneuver_id"}] ++
          ~w(scenario_ids source_activity_ids replacement_activity_ids) ++
          [
            {"statuses", "execution_uncertainty_status"},
            {"sources", "execution_uncertainty_source"},
            {"maps", "execution_uncertainty"},
            {"timing_3sigma_values_s", "timing_3sigma_s"},
            {"timing_3sigma_threshold_values_s", "timing_3sigma_threshold_s"},
            {"delta_v_3sigma_vectors_km_s", "delta_v_3sigma_km_s"},
            {"delta_v_3sigma_magnitude_values_km_s", "delta_v_3sigma_magnitude_km_s"},
            {"delta_v_3sigma_magnitude_threshold_values_km_s",
             "delta_v_3sigma_magnitude_threshold_km_s"}
          ] ++
          ~w(start_values_s end_values_s changed_fields required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    model_acceptance: %{
      prefix: "model_acceptance_",
      match: [%{"feedback_scope" => "model_acceptance"}, %{"type" => "model_acceptance_pressure"}],
      fields:
        ~w(report_ids) ++
          [
            {"intended_uses", "intended_use"},
            {"statuses", "model_acceptance_status"},
            {"model_ids", "model_id"},
            {"model_statuses", "model_status"},
            {"validation_levels", "validation_level"},
            {"model_reasons", "model_reason"},
            {"status_count_maps", "status_counts"},
            {"validation_level_count_maps", "validation_level_counts"},
            {"model_ids_by_status", "model_ids_by_status"},
            {"model_ids_by_validation_level", "model_ids_by_validation_level"},
            {"model_ids_by_intended_use", "model_ids_by_intended_use"}
          ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries)
    },
    objective_satisfaction: %{
      prefix: "objective_satisfaction_pressure_",
      match: %{"feedback_scope" => "objective_satisfaction"},
      fields:
        ~w(risk_types objective_ids objective_types) ++
          [
            {"objective_statuses", "objective_status"},
            {"source_objective_statuses", "source_objective_status"}
          ] ++
          ~w(latency_objective_values target_ids scenario_ids spacecraft_ids branch_ids ground_station_ids collection_ids product_ids payload_ids instrument_ids start_values_s end_values_s required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb max_latency_values_s planned_latency_values_s required_observation_values planned_observation_values priorities latitude_values_deg longitude_values_deg minimum_elevation_values_deg source_activity_ids) ++
          [
            {"missed_downlink_activity_ids",
             ["missed_downlink_activity_id", "missed_downlink_activity_ids"]}
          ] ++
          ~w(realized_statuses contact_results observation_success_factor_values image_quality_score_values image_quality_statuses image_quality_sources cloud_cover_fraction_values blur_score_values) ++
          [
            {"quality_feedback_sources", "quality_feedback_source"},
            {"candidate_window_maps", ["candidate_windows"]},
            {"allowed_scenario_ids", ["allowed_scenario_ids"]},
            {"spacecraft_constraint_maps", ["spacecraft_constraints"]},
            {"coverage_objective_ids", "coverage_objective_id"}
          ] ++
          ~w(downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    objective_tradeoff: %{
      prefix: "objective_tradeoff_pressure_",
      match: %{"feedback_scope" => "objective_tradeoff"},
      fields:
        ~w(risk_types objective_ids objective_types latency_objective_values target_ids scenario_ids branch_ids ground_station_ids collection_ids product_ids payload_ids instrument_ids start_values_s end_values_s required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb max_latency_values_s planned_latency_values_s required_observation_values planned_observation_values priorities latitude_values_deg longitude_values_deg minimum_elevation_values_deg source_activity_ids) ++
          [
            {"score_values", "score"},
            {"score_delta_from_selected_values", "score_delta_from_selected"}
          ] ++
          ~w(score_term_maps feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    operational_feedback: %{
      prefix: "strategy_operational_feedback_",
      match: %{
        ["type", "risk_type"] =>
          {:in,
           [
             "contact_success_rate_low",
             "observation_success_rate_low",
             "station_throughput_factor_low"
           ]}
      },
      fields:
        ~w(risk_types activity_ids scenario_ids timeline_ids source_activity_ids replacement_activity_ids) ++
          [{"contact_success_factor_values", "contact_success_factor"}] ++
          ~w(observation_success_factor_values) ++
          [{"station_throughput_factor_values", "station_throughput_factor"}] ++
          ~w(contact_results) ++
          [{"observation_results", "observation_result"}] ++
          ~w(realized_statuses ground_station_ids planned_ground_station_ids realized_ground_station_ids ground_station_match_statuses directions planned_directions realized_directions direction_match_statuses source_window_ids planned_source_window_ids realized_source_window_ids source_window_match_statuses) ++
          [{"contact_identity_mismatch_fields", ["contact_identity_mismatch_fields"]}] ++
          ~w(target_ids) ++
          [
            {"planned_target_ids", "planned_target_id"},
            {"realized_target_ids", "realized_target_id"},
            {"target_match_statuses", "target_match_status"}
          ] ++
          ~w(collection_ids) ++
          [
            {"planned_collection_ids", "planned_collection_id"},
            {"realized_collection_ids", "realized_collection_id"},
            {"collection_match_statuses", "collection_match_status"}
          ] ++
          ~w(product_ids) ++
          [
            {"planned_product_ids", ["planned_product_id", "planned_product_ids"]},
            {"realized_product_ids", ["realized_product_id", "realized_product_ids"]},
            {"product_match_statuses", ["product_match_status", "product_ids_match_status"]}
          ] ++
          ~w(payload_ids) ++
          [
            {"planned_payload_ids", "planned_payload_id"},
            {"realized_payload_ids", "realized_payload_id"},
            {"payload_match_statuses", "payload_match_status"}
          ] ++
          ~w(instrument_ids) ++
          [
            {"planned_instrument_ids", "planned_instrument_id"},
            {"realized_instrument_ids", "realized_instrument_id"},
            {"instrument_match_statuses", "instrument_match_status"},
            {"observation_identity_mismatch_fields", ["observation_identity_mismatch_fields"]},
            {"pointing_statuses", "pointing_status"},
            {"pointing_error_values_deg", "pointing_error_deg"},
            {"attitude_statuses", "attitude_status"},
            {"attitude_error_values_deg", "attitude_error_deg"},
            {"lighting_condition_match_statuses", "lighting_condition_match_status"},
            {"planned_lighting_conditions", "planned_lighting_condition"},
            {"realized_lighting_conditions", "realized_lighting_condition"},
            {"lighting_condition_details", "lighting_condition_detail"},
            {"lighting_confidence_values", "lighting_confidence"},
            {"eclipse_overlap_fraction_values", "eclipse_overlap_fraction"}
          ] ++
          ~w(image_quality_score_values image_quality_statuses image_quality_sources cloud_cover_fraction_values blur_score_values actual_throughput_values_mb) ++
          [{"estimated_throughput_values_mb", "estimated_throughput_mb"}] ++
          ~w(start_values_s end_values_s changed_fields status_transition_maps transition_types transition_categories transition_reasons required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    provider_reservation_request: %{
      prefix: "provider_reservation_request_",
      match: [
        %{"feedback_scope" => "contact_allocation_provider_reservation_request"},
        %{"type" => "provider_reservation_request_review"}
      ],
      fields:
        ~w(contact_ids source_activity_ids ground_station_ids directions station_reservation_ids station_reserved_by station_reservation_statuses station_reservation_expiration_statuses station_reservation_match_statuses) ++
          [
            {"statuses", "provider_reservation_request_status"},
            {"row_scopes", "provider_reservation_row_scope"}
          ] ++
          ~w(required_operator_actions assumption_maps feedback_sources feedback_scopes trust_boundaries)
    },
    refresh_budget: %{
      prefix: "refresh_budget_",
      match: [%{"feedback_scope" => "refresh_budget"}, %{"type" => "refresh_budget_pressure"}],
      fields:
        [
          {"statuses", "refresh_budget_status"},
          {"candidate_limit_statuses", "candidate_limit_status"},
          {"input_candidate_count_values", "input_candidate_count"},
          {"kept_candidate_count_values", "kept_candidate_count"},
          {"dropped_candidate_count_values", "dropped_candidate_count"},
          {"invalid_limit_count_values", "invalid_limit_count"},
          {"current_max_candidate_activity_values", "current_max_candidate_activities"},
          {"relaxed_max_candidate_activity_values", "relaxed_max_candidate_activities"}
        ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries)
    },
    relay_data_path: %{
      prefix: "relay_data_path_",
      match: %{["type", "risk_type"] => "relay_data_path_pressure"},
      fields:
        ~w(risk_types ground_station_ids) ++
          [
            {"route_ids", ["route_id", "route_ids"]},
            {"source_spacecraft_ids", ["source_spacecraft_id", "source_spacecraft_ids"]},
            {"relay_spacecraft_ids", ["relay_spacecraft_ids"]},
            {"relay_chain_spacecraft_ids", ["relay_chain_spacecraft_ids"]},
            {"relay_hop_count_values", "relay_hop_count"},
            {"ground_downlink_contact_ids",
             ["ground_downlink_contact_id", "ground_downlink_contact_ids"]},
            {"custody_statuses", "custody_status"},
            {"latency_values_s", "latency_s"},
            {"latency_limit_values_s", "latency_limit_s"},
            {"latency_statuses", "latency_status"},
            {"risk_statuses", "risk_status"},
            {"risk_reasons", ["risk_reasons"]},
            {"product_ids", ["product_ids"]},
            {"collection_ids", ["collection_ids"]},
            {"route_count_values", "route_count"},
            {"relay_route_count_values", "relay_route_count"},
            {"direct_downlink_route_count_values", "direct_downlink_route_count"},
            {"custody_status_count_maps", "custody_status_counts"},
            {"latency_status_count_maps", "latency_status_counts"},
            {"risk_status_count_maps", "risk_status_counts"},
            {"route_ids_by_custody_status", "route_ids_by_custody_status"},
            {"route_ids_by_latency_status", "route_ids_by_latency_status"},
            {"route_ids_by_risk_status", "route_ids_by_risk_status"},
            {"route_ids_by_ground_station_id", "route_ids_by_ground_station_id"}
          ] ++
          ~w(feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    },
    resource_filter: %{
      prefix: "resource_filter_pressure_",
      match: %{"feedback_scope" => "resource_filter"},
      fields:
        ~w(risk_types scenario_ids spacecraft_ids resource_fields available_values source_activity_ids start_values_s end_values_s suppressed_reasons source_quality_values) ++
          [
            {"resource_trust_boundary_statuses", "resource_trust_boundary_status"},
            {"fuel_margin_values",
             {:first, %{"resource_field" => "fuel_margin"},
              ["fuel_margin", "resource_margin_value"]}},
            {"fuel_margin_threshold_values",
             {:first, %{"resource_field" => "fuel_margin"},
              ["fuel_margin_threshold", "resource_margin_threshold"]}}
          ] ++
          ~w(power_margin_values power_margin_threshold_values storage_margin_values storage_margin_threshold_values downlink_margin_values downlink_margin_threshold_values thermal_margin_values_c thermal_margin_threshold_values_c) ++
          [
            {"operator_training_requirement_count_values", "operator_training_requirement_count"},
            {"required_operator_roles", ["required_operator_roles"]}
          ] ++ ~w(feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    resource_margin: %{
      prefix: "resource_margin_",
      match: [
        %{
          "resource_field" =>
            {:in,
             [
               "fuel_margin",
               "power_margin",
               "storage_margin",
               "downlink_margin",
               "thermal_margin_c"
             ]}
        },
        %{
          "type" =>
            {:in,
             [
               "fuel_margin_low",
               "power_margin_low",
               "storage_margin_low",
               "downlink_margin_low",
               "thermal_margin_c_low"
             ]}
        }
      ],
      fields:
        [{"risk_types", "resource_margin_risk_type"}] ++
          ~w(spacecraft_ids scenario_ids timeline_ids source_activity_ids replacement_activity_ids) ++
          [{"fields", "resource_field"}] ++
          ~w(values) ++
          [
            {"threshold_values", "resource_margin_threshold"},
            {"field_value_maps", "resource_margin_field_value"}
          ] ++
          ~w(source_quality_values start_values_s end_values_s) ++
          [{"diff_statuses", "diff_status"}] ++
          ~w(changed_fields required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    resource_projection: %{
      prefix: "resource_projection_pressure_",
      match: %{"feedback_scope" => "resource_projection"},
      fields:
        ~w(risk_types scenario_ids spacecraft_ids ground_station_ids resource_fields source_activity_ids required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb start_values_s end_values_s downlink_demand_sources downlink_completion_sources available_values) ++
          [
            {"degraded_values", "degraded"},
            {"payload_available_values", "payload_available"},
            {"spacecraft_available_values", "spacecraft_available"},
            {"antenna_available_values", "antenna_available"}
          ] ++
          ~w(modes) ++
          [{"incompatible_activity_types", ["incompatible_activity_types"]}] ++
          ~w(storage_margin_values storage_margin_threshold_values) ++
          [{"projected_storage_overflow_values_mb", "projected_storage_overflow_mb"}] ++
          ~w(downlink_margin_values downlink_margin_threshold_values) ++
          [{"projected_downlink_shortfall_values_mb", "projected_downlink_shortfall_mb"}] ++
          ~w(power_margin_values power_margin_threshold_values) ++
          [{"projected_battery_overuse_values_wh", "projected_battery_overuse_wh"}] ++
          ~w(thermal_margin_values_c thermal_margin_threshold_values_c source_quality_values feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    schema_validation: %{
      prefix: "schema_validation_",
      match: [
        %{"feedback_scope" => "schema_validation"},
        %{"type" => "schema_validation_pressure"}
      ],
      fields:
        [
          {"statuses", "validation_status"},
          {"modes", "validation_mode"},
          {"validated_contracts", "validated_contract"},
          {"artifact_families", "validated_artifact_family"},
          {"artifact_paths", "artifact_path"},
          {"issue_severities", "issue_severity"},
          {"issue_paths", "issue_path"},
          {"error_count_values", "error_count"},
          {"warning_count_values", "warning_count"},
          {"remediation_count_values", "remediation_count"},
          {"remediation_categories", "remediation_category"},
          {"remediation_actions", "remediation_action"}
        ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries)
    },
    score_term: %{
      prefix: "score_term_pressure_",
      match: %{"feedback_scope" => "score_term"},
      fields:
        ~w(risk_types objective_ids objective_types latency_objective_values target_ids scenario_ids branch_ids ground_station_ids collection_ids product_ids payload_ids instrument_ids start_values_s end_values_s required_contact_values planned_contact_values required_downlink_values_mb planned_downlink_values_mb max_latency_values_s planned_latency_values_s required_observation_values planned_observation_values priorities latitude_values_deg longitude_values_deg minimum_elevation_values_deg source_activity_ids) ++
          [
            {"keys", "score_term_key"},
            {"values", "score_term_value"},
            {"timeline_score_values", "timeline_score"}
          ] ++
          ~w(score_term_maps downlink_demand_sources downlink_completion_sources feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    station_calendar: %{
      prefix: "station_calendar_pressure_",
      match: [
        %{"feedback_scope" => "station_calendar"},
        %{
          ["type", "risk_type"] =>
            {:in,
             ["ground_station_reserved", "ground_station_outage", "reduced_downlink_capacity"]}
        }
      ],
      fields:
        ~w(risk_types ground_station_ids start_values_s end_values_s capacity_fraction_values station_availabilities station_contention_statuses station_calendar_entry_ids station_calendar_provider_ids station_calendar_provider_entry_ids station_calendar_directions station_calendar_statuses) ++
          [
            {"station_calendar_overlap_count_values", "station_calendar_overlap_count"},
            {"station_calendar_overlap_entry_ids", ["station_calendar_overlap_entry_ids"]},
            {"station_calendar_overlap_availabilities",
             ["station_calendar_overlap_availabilities"]},
            {"station_calendar_entry_ambiguous_values", "station_calendar_entry_ambiguous"},
            {"station_calendar_ambiguous_entry_count_values",
             "station_calendar_ambiguous_entry_count"},
            {"station_calendar_ambiguous_entry_ids", ["station_calendar_ambiguous_entry_ids"]},
            {"station_calendar_reservation_overlap_count_values",
             "station_calendar_reservation_overlap_count"},
            {"station_calendar_reservation_ids", ["station_calendar_reservation_ids"]},
            {"station_calendar_reserved_by", ["station_calendar_reserved_by"]},
            {"station_calendar_reservation_statuses", ["station_calendar_reservation_statuses"]}
          ] ++
          ~w(station_calendar_trust_boundary_statuses) ++
          [
            {"station_reservation_ids", ["station_reservation_id", "reservation_id"]},
            {"station_reserved_by", ["station_reserved_by", "reserved_by"]},
            {"station_reservation_statuses", ["station_reservation_status", "reservation_status"]}
          ] ++
          ~w(station_reservation_match_statuses) ++
          [{"station_reservation_expires_at_values_s", "station_reservation_expires_at_s"}] ++
          ~w(station_reservation_expiration_statuses) ++
          [
            {"provider_calendar_contention_group_ids", "provider_calendar_contention_group_id"},
            {"provider_calendar_contention_statuses", "provider_calendar_contention_status"},
            {"provider_calendar_contention_entry_ids",
             ["provider_calendar_contention_entry_ids"]},
            {"provider_calendar_contention_provider_ids",
             ["provider_calendar_contention_provider_ids"]},
            {"provider_calendar_contention_provider_entry_ids",
             ["provider_calendar_contention_provider_entry_ids"]},
            {"provider_calendar_contention_availabilities",
             ["provider_calendar_contention_availabilities"]},
            {"provider_calendar_contention_directions",
             ["provider_calendar_contention_directions"]},
            {"provider_calendar_contention_reservation_ids",
             ["provider_calendar_contention_reservation_ids"]},
            {"provider_calendar_contention_reserved_by",
             ["provider_calendar_contention_reserved_by"]},
            {"provider_calendar_contention_reservation_statuses",
             ["provider_calendar_contention_reservation_statuses"]},
            {"provider_calendar_contention_trust_boundary_statuses",
             ["provider_calendar_contention_trust_boundary_statuses"]},
            {"provider_calendar_contention_overlap_pairs",
             ["provider_calendar_contention_overlap_pairs"]}
          ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes trust_boundaries derivation_reasons)
    },
    station_reservation_conflict: %{
      prefix: "station_reservation_conflict_",
      match: %{
        "feedback_scope" => "contact_allocation",
        "station_reservation_match_status" => :present
      },
      fields:
        ~w(contact_ids source_activity_ids ground_station_ids) ++
          [
            {"reservation_ids", "station_reservation_id"},
            {"reserved_by", "station_reserved_by"},
            {"statuses", "station_reservation_status"},
            {"expiration_statuses", "station_reservation_expiration_status"},
            {"match_statuses", "station_reservation_match_status"},
            {"expires_at_values_s", "station_reservation_expires_at_s"}
          ] ++ ~w(derivation_reasons feedback_sources feedback_scopes trust_boundaries)
    },
    station_reservation_hold_import_readiness: %{
      prefix: "",
      match: [
        %{"station_reservation_hold_import_status" => :present},
        %{"station_reservation_hold_import_readiness_status" => :present},
        %{"source_station_reservation_hold_import_readiness_summary" => :present}
      ],
      fields: [
        {"station_reservation_hold_import_statuses", "station_reservation_hold_import_status"},
        {"station_reservation_hold_expiration_statuses", "station_reservation_expiration_status"},
        {"station_reservation_hold_import_readiness_summary_models",
         "station_reservation_hold_import_readiness_summary_model"},
        {"station_reservation_hold_import_readiness_sources",
         "station_reservation_hold_import_readiness_source"},
        {"station_reservation_hold_import_readiness_source_artifact_types",
         "station_reservation_hold_import_readiness_source_artifact_type"},
        {"station_reservation_hold_import_readiness_statuses",
         "station_reservation_hold_import_readiness_status"},
        {"station_reservation_hold_import_classifications",
         "station_reservation_hold_import_classification"},
        {"station_reservation_hold_count_values", "station_reservation_hold_count"},
        {"station_reservation_hold_ids", ["station_reservation_hold_ids"]},
        {"station_reservation_hold_ids_by_import_status",
         "station_reservation_hold_ids_by_import_status"},
        {"station_reservation_hold_ids_by_required_import_action",
         "station_reservation_hold_ids_by_required_import_action"},
        {"station_reservation_hold_ids_by_direction",
         "station_reservation_hold_ids_by_direction"},
        {"station_reservation_hold_ids_by_direction_and_ground_station_id",
         "station_reservation_hold_ids_by_direction_and_ground_station_id"},
        {"station_reservation_hold_contact_ids", "contact_id"},
        {"station_reservation_hold_contact_ids_by_import_status",
         "station_reservation_hold_contact_ids_by_import_status"},
        {"station_reservation_hold_contact_ids_by_expiration_status",
         "station_reservation_hold_contact_ids_by_expiration_status"},
        {"station_reservation_hold_contact_ids_by_direction",
         "station_reservation_hold_contact_ids_by_direction"},
        {"station_reservation_hold_contact_ids_by_direction_and_ground_station_id",
         "station_reservation_hold_contact_ids_by_direction_and_ground_station_id"},
        {"station_reservation_hold_import_status_count_maps",
         "station_reservation_hold_import_status_counts"},
        {"station_reservation_hold_required_import_action_count_maps",
         "station_reservation_hold_required_import_action_counts"},
        {"station_reservation_hold_import_execution_boundaries",
         "station_reservation_hold_import_execution_boundary"},
        {"station_reservation_hold_provider_write_values",
         "station_reservation_hold_provider_write"},
        {"station_reservation_hold_scheduler_write_values",
         "station_reservation_hold_scheduler_write"},
        {"station_reservation_hold_reservation_acceptance_values",
         "station_reservation_hold_reservation_acceptance"},
        {"station_reservation_hold_feedback_sources", "feedback_source"},
        {"station_reservation_hold_feedback_scopes", "feedback_scope"},
        {"station_reservation_hold_trust_boundaries", "trust_boundary"},
        {"source_station_reservation_hold_import_readiness_summaries",
         "source_station_reservation_hold_import_readiness_summary"}
      ]
    },
    validation_safety_case: %{
      prefix: "validation_safety_case_",
      match: [
        %{"feedback_scope" => "validation_safety_case"},
        %{"type" => "validation_safety_case_pressure"}
      ],
      fields:
        ~w(report_ids) ++
          [
            {"statuses", "validation_safety_case_status"},
            {"evidence_statuses", "evidence_status"},
            {"input_contracts", ["input_contract", "input_contracts"]},
            {"evidence_refs", "evidence_ref"},
            {"evidence_count_values", "evidence_count"},
            {"accepted_evidence_count_values", "accepted_evidence_count"},
            {"review_required_evidence_count_values", "review_required_evidence_count"},
            {"blocked_evidence_count_values", "blocked_evidence_count"},
            {"model_blocked_count_values", "model_blocked_count"},
            {"quality_gate_review_count_values", "quality_gate_review_count"},
            {"quality_gate_blocked_count_values", "quality_gate_blocked_count"},
            {"schema_error_count_values", "schema_error_count"},
            {"schema_warning_count_values", "schema_warning_count"},
            {"evidence_status_count_maps", "evidence_status_counts"},
            {"evidence_refs_by_status", "evidence_refs_by_status"},
            {"evidence_refs_by_contract", "evidence_refs_by_contract"}
          ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries)
    }
  ]

  @doc "The `{family, declaration}` pairs (fields still carry bare vocabulary names)."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
