defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :rank, :integer, required: true

  field :import_action,
        enum([
          "import_proposed_contact",
          "import_strategy_recommendation",
          "review_strategy_branch_alternative",
          "record_realized_feedback",
          "review_realized_feedback",
          "review_operational_timeline",
          "review_contact_contention",
          "review_contact_contention_resolution",
          "review_command_window",
          "review_station_calendar",
          "review_station_reservation",
          "review_link_capacity",
          "review_contact_allocation",
          "review_contact_allocation_capacity_pack",
          "review_provider_reservation_request",
          "review_contact_intent",
          "review_candidate_rejection",
          "review_provider_counteroffer",
          "review_candidate_diff",
          "review_refresh_freshness",
          "review_refresh_budget",
          "review_constraint",
          "review_objective_satisfaction",
          "review_resource_projection",
          "review_contact_suppression",
          "review_resource_suppression",
          "review_maneuver",
          "review_timeline_diff",
          "review_timeline_dependency_impact",
          "review_timeline_publication",
          "review_timeline_precondition",
          "review_timeline_lifecycle_state",
          "review_timeline_preservation",
          "review_timeline_integrity",
          "review_approval_requirement",
          "review_policy_escalation",
          "review_timeline_protection",
          "review_warning",
          "review_risk",
          "review_strategy_recommendation",
          "review_strategy_tradeoff",
          "review_local_search",
          "review_score_term",
          "review_objective_tradeoff",
          "review_ranking_comparison",
          "review_pareto_frontier",
          "review_schema_validation",
          "review_execution",
          "review_operational_readiness",
          "review_quality_gate",
          "review_operator_row",
          "import_replacement_activity",
          "cancel_source_activity",
          "suppress_source_activity",
          "record_preserved_executed_activity",
          "record_preserved_activity",
          "review_plan_delta"
        ]),
        required: true

  field :import_status,
        enum([
          "blocked_missing_cadence_import",
          "not_applicable",
          "ready_for_import",
          "review_required_before_import"
        ]),
        required: true

  field :action, :string
  field :activity_count, :integer, min: 0
  field :activity_id, :stable_id
  field :activity_type, :string
  field :actual_contact_duration_s, :number
  field :actual_data_rate_mb_s, :number
  field :actual_data_rate_mbps, :number
  field :actual_downlink_rate_mb_s, :number
  field :actual_downlink_rate_mbps, :number
  field :actual_duration_s, :number
  field :actual_temperature_c, :number

  field :adapter_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :adapter_context_count, :integer, min: 0
  field :adapter_trust_boundary_declared_count, :integer, min: 0
  field :adapter_trust_boundary_missing_count, :integer, min: 0
  field :adapter_trust_boundary_untrusted_count, :integer, min: 0
  field :allow_overlap, :boolean
  field :analysis_gate_count, :integer, min: 0

  field :analysis_mode,
        enum([
          "analysis_only",
          "simulation",
          "rehearsal",
          "trade_study",
          "training",
          "not_for_execution"
        ])

  field :analysis_mode_source, :string
  field :antenna_available, :boolean
  field :antenna_available_match_status, :string

  field :approval_requirements,
        list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ApprovalRequirements))

  field :approval_rule_matches,
        list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalRuleMatches))

  field :approval_status, :string
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :attitude_error_deg, :number
  field :attitude_mode, :string
  field :attitude_mode_match_status, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_status, :string
  field :attitude_target_id, :stable_id
  field :attitude_target_match_status, :string
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :blocked_gate_count, :integer, min: 0
  field :blocked_import_count, :integer, min: 0
  field :blocked_precondition_count, :integer, min: 0
  field :blocked_precondition_types, list_of(:string)
  field :blur_score, :number, min: 0.0, max: 1.0
  field :blur_score_delta, :number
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
  field :cadence_import_contract, :string
  field :cadence_import_id, :stable_id
  field :cadence_import_status, enum(["invalid", "missing", "not_applicable", "present"])
  field :cadence_import_status_counts, map_of(integer(min: 0))
  field :cadence_import_type, :string
  field :candidate_diff_changed_field_count, :integer, min: 0
  field :candidate_diff_changed_fields, list_of(:string)
  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_fraction_max, :number, min: 0.0, max: 1.0
  field :capacity_fraction_min, :number, min: 0.0, max: 1.0
  field :capacity_pack_contact_ids_by_direction, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_contact_ids_by_direction, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_group_ids, list_of(:stable_id)
  field :capacity_pack_max_required_capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_max_used_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_min_capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_pack_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_required_capacity_sources, list_of(:string)
  field :capacity_pack_risk_capacity_fraction_values, list_of(number(min: 0.0, max: 1.0))
  field :capacity_pack_risk_contact_ids, list_of(:stable_id)
  field :capacity_pack_risk_derivation_reasons, list_of(:string)
  field :capacity_pack_risk_feedback_scopes, list_of(:string)
  field :capacity_pack_risk_feedback_sources, list_of(:string)
  field :capacity_pack_risk_ground_station_ids, list_of(:stable_id)
  field :capacity_pack_risk_group_ids, list_of(:stable_id)
  field :capacity_pack_risk_required_capacity_fraction_sources, list_of(:string)
  field :capacity_pack_risk_required_capacity_fraction_values, list_of(number(min: 0.0, max: 1.0))
  field :capacity_pack_risk_source_activity_ids, list_of(:stable_id)
  field :capacity_pack_risk_statuses, list_of(:string)
  field :capacity_pack_risk_trust_boundaries, list_of(:string)
  field :capacity_pack_risk_unused_fraction_values, list_of(number(min: 0.0, max: 1.0))
  field :capacity_pack_risk_used_fraction_values, list_of(number(min: 0.0, max: 1.0))
  field :capacity_pack_selected_contact_ids_by_direction, map_of(list_of(:stable_id))
  field :capacity_pack_selected_required_capacity_fraction_by_direction, map_of(number(min: 0.0))
  field :capacity_pack_statuses, list_of(:string)
  field :capacity_pack_total_required_capacity_fraction, :number, min: 0.0
  field :capacity_packed_contact_ids, list_of(:string)

  field :capacity_requirement_rows, list_of(:object) do
    field :contact_id, :stable_id, required: true
    field :required_capacity_fraction, :number, required: true, min: 0.0, max: 1.0
    field :required_capacity_fraction_source, :string, required: true
    field :allocation_reason, :string
    field :allocation_status, :string
    field :capacity_pack_status, :string
  end

  field :carrier_lock, :boolean
  field :changed_field_counts, map_of(integer(min: 0))
  field :changed_fields, list_of(:string)
  field :changed_source_activity_count, :integer, min: 0
  field :changed_source_timeline_count, :integer, min: 0
  field :changed_timeline_ids, list_of(:stable_id)
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :cloud_cover_fraction_delta, :number
  field :coding_scheme, :string
  field :coding_scheme_match_status, :string
  field :collection_id, :stable_id
  field :collection_ids, list_of(:stable_id)
  field :combined_source_branch_ids, list_of(:stable_id)
  field :command_authority_status, :string
  field :command_authority_status_match_status, :string
  field :command_authorized, :boolean
  field :command_authorized_match_status, :string
  field :command_safety_checked, :boolean
  field :command_safety_checked_match_status, :string
  field :command_safety_status, :string
  field :command_safety_status_match_status, :string
  field :contact_allocation_pressure_allocation_reasons, list_of(:string)
  field :contact_allocation_pressure_allocation_statuses, list_of(:string)
  field :contact_allocation_pressure_approval_statuses, list_of(:string)
  field :contact_allocation_pressure_contact_ids, list_of(:stable_id)
  field :contact_allocation_pressure_contact_results, list_of(:string)
  field :contact_allocation_pressure_derivation_reasons, list_of(:string)
  field :contact_allocation_pressure_downlink_completion_sources, list_of(:string)
  field :contact_allocation_pressure_downlink_demand_sources, list_of(:string)
  field :contact_allocation_pressure_effective_allocation_statuses, list_of(:string)
  field :contact_allocation_pressure_end_values_s, list_of(:number)
  field :contact_allocation_pressure_feedback_scopes, list_of(:string)
  field :contact_allocation_pressure_feedback_sources, list_of(:string)
  field :contact_allocation_pressure_ground_station_ids, list_of(:stable_id)
  field :contact_allocation_pressure_planned_contact_values, list_of(:number)
  field :contact_allocation_pressure_planned_downlink_values_mb, list_of(:number)
  field :contact_allocation_pressure_policy_bundle_ids, list_of(:stable_id)
  field :contact_allocation_pressure_policy_classifications, list_of(:string)
  field :contact_allocation_pressure_realized_statuses, list_of(:string)
  field :contact_allocation_pressure_required_contact_values, list_of(:number)
  field :contact_allocation_pressure_required_downlink_values_mb, list_of(:number)
  field :contact_allocation_pressure_review_statuses, list_of(:string)
  field :contact_allocation_pressure_risk_types, list_of(:string)
  field :contact_allocation_pressure_scenario_ids, list_of(:stable_id)
  field :contact_allocation_pressure_source_activity_ids, list_of(:stable_id)
  field :contact_allocation_pressure_source_window_ids, list_of(:stable_id)
  field :contact_allocation_pressure_spacecraft_ids, list_of(:stable_id)
  field :contact_allocation_pressure_start_values_s, list_of(:number)
  field :contact_allocation_pressure_station_calendar_directions, list_of(:string)
  field :contact_allocation_pressure_station_calendar_entry_ids, list_of(:stable_id)
  field :contact_allocation_pressure_station_calendar_entry_statuses, list_of(:string)
  field :contact_allocation_pressure_station_reservation_ids, list_of(:stable_id)
  field :contact_allocation_pressure_station_reservation_match_statuses, list_of(:string)
  field :contact_allocation_pressure_station_reservation_statuses, list_of(:string)
  field :contact_allocation_pressure_station_reserved_by, list_of(:string)
  field :contact_allocation_pressure_trust_boundaries, list_of(:string)
  field :contact_contention_pressure_approval_statuses, list_of(:string)
  field :contact_contention_pressure_contact_ids, list_of(:stable_id)
  field :contact_contention_pressure_contention_contact_ids, list_of(:stable_id)
  field :contact_contention_pressure_derivation_reasons, list_of(:string)
  field :contact_contention_pressure_downlink_completion_sources, list_of(:string)
  field :contact_contention_pressure_downlink_demand_sources, list_of(:string)
  field :contact_contention_pressure_end_values_s, list_of(:number)
  field :contact_contention_pressure_feedback_scopes, list_of(:string)
  field :contact_contention_pressure_feedback_sources, list_of(:string)
  field :contact_contention_pressure_ground_station_ids, list_of(:stable_id)
  field :contact_contention_pressure_group_ids, list_of(:stable_id)
  field :contact_contention_pressure_operator_action_reasons, list_of(:string)
  field :contact_contention_pressure_planned_contact_values, list_of(:number)
  field :contact_contention_pressure_planned_downlink_values_mb, list_of(:number)
  field :contact_contention_pressure_required_contact_values, list_of(:number)
  field :contact_contention_pressure_required_downlink_values_mb, list_of(:number)
  field :contact_contention_pressure_required_operator_actions, list_of(:string)
  field :contact_contention_pressure_resource_scopes, list_of(:string)
  field :contact_contention_pressure_risk_types, list_of(:string)
  field :contact_contention_pressure_scenario_ids, list_of(:stable_id)
  field :contact_contention_pressure_source_activity_ids, list_of(:stable_id)
  field :contact_contention_pressure_source_window_ids, list_of(:stable_id)
  field :contact_contention_pressure_spacecraft_ids, list_of(:stable_id)
  field :contact_contention_pressure_start_values_s, list_of(:number)
  field :contact_contention_pressure_trust_boundaries, list_of(:string)
  field :contact_contention_resolution_pressure_contact_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_derivation_reasons, list_of(:string)
  field :contact_contention_resolution_pressure_downlink_completion_sources, list_of(:string)
  field :contact_contention_resolution_pressure_downlink_demand_sources, list_of(:string)
  field :contact_contention_resolution_pressure_end_values_s, list_of(:number)
  field :contact_contention_resolution_pressure_feedback_scopes, list_of(:string)
  field :contact_contention_resolution_pressure_feedback_sources, list_of(:string)
  field :contact_contention_resolution_pressure_ground_station_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_planned_contact_values, list_of(:number)
  field :contact_contention_resolution_pressure_planned_downlink_values_mb, list_of(:number)
  field :contact_contention_resolution_pressure_priority_override_contact_ids, list_of(:stable_id)

  field :contact_contention_resolution_pressure_priority_override_count_values,
        list_of(integer(min: 0))

  field :contact_contention_resolution_pressure_required_contact_values, list_of(:number)
  field :contact_contention_resolution_pressure_required_downlink_values_mb, list_of(:number)
  field :contact_contention_resolution_pressure_resolution_selection_rules, list_of(:string)
  field :contact_contention_resolution_pressure_review_statuses, list_of(:string)
  field :contact_contention_resolution_pressure_risk_types, list_of(:string)
  field :contact_contention_resolution_pressure_scenario_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_selected_contact_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_selected_priority_sources, list_of(:string)
  field :contact_contention_resolution_pressure_selection_reasons, list_of(:string)
  field :contact_contention_resolution_pressure_source_activity_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_source_window_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_spacecraft_ids, list_of(:stable_id)
  field :contact_contention_resolution_pressure_start_values_s, list_of(:number)
  field :contact_contention_resolution_pressure_trust_boundaries, list_of(:string)
  field :contact_duration_s, :number
  field :contact_filter_pressure_contact_ids, list_of(:stable_id)
  field :contact_filter_pressure_derivation_reasons, list_of(:string)
  field :contact_filter_pressure_downlink_completion_sources, list_of(:string)
  field :contact_filter_pressure_downlink_demand_sources, list_of(:string)
  field :contact_filter_pressure_end_values_s, list_of(:number)
  field :contact_filter_pressure_feedback_scopes, list_of(:string)
  field :contact_filter_pressure_feedback_sources, list_of(:string)
  field :contact_filter_pressure_ground_station_ids, list_of(:stable_id)
  field :contact_filter_pressure_planned_contact_values, list_of(:number)
  field :contact_filter_pressure_planned_downlink_values_mb, list_of(:number)
  field :contact_filter_pressure_required_contact_values, list_of(:number)
  field :contact_filter_pressure_required_downlink_values_mb, list_of(:number)
  field :contact_filter_pressure_review_statuses, list_of(:string)
  field :contact_filter_pressure_risk_types, list_of(:string)
  field :contact_filter_pressure_scenario_ids, list_of(:stable_id)
  field :contact_filter_pressure_source_activity_ids, list_of(:stable_id)
  field :contact_filter_pressure_source_window_ids, list_of(:stable_id)
  field :contact_filter_pressure_spacecraft_ids, list_of(:stable_id)
  field :contact_filter_pressure_start_values_s, list_of(:number)
  field :contact_filter_pressure_station_calendar_entry_ids, list_of(:stable_id)
  field :contact_filter_pressure_station_calendar_entry_statuses, list_of(:string)
  field :contact_filter_pressure_station_reservation_ids, list_of(:stable_id)
  field :contact_filter_pressure_station_reservation_match_statuses, list_of(:string)
  field :contact_filter_pressure_station_reservation_statuses, list_of(:string)
  field :contact_filter_pressure_station_reserved_by, list_of(:string)
  field :contact_filter_pressure_suppressed_reasons, list_of(:string)
  field :contact_filter_pressure_trust_boundaries, list_of(:string)
  field :contact_intent_pressure_approval_statuses, list_of(:string)
  field :contact_intent_pressure_cadence_import_statuses, list_of(:string)
  field :contact_intent_pressure_contact_ids, list_of(:stable_id)
  field :contact_intent_pressure_derivation_reasons, list_of(:string)
  field :contact_intent_pressure_end_values_s, list_of(:number)
  field :contact_intent_pressure_feedback_scopes, list_of(:string)
  field :contact_intent_pressure_feedback_sources, list_of(:string)
  field :contact_intent_pressure_gate_statuses, list_of(:string)
  field :contact_intent_pressure_ground_station_ids, list_of(:stable_id)
  field :contact_intent_pressure_invalid_activity_input_reasons, list_of(:string)
  field :contact_intent_pressure_invalid_activity_input_values, list_of(:boolean)
  field :contact_intent_pressure_invalid_cadence_import_reasons, list_of(:string)
  field :contact_intent_pressure_invalid_cadence_import_values, list_of(:boolean)
  field :contact_intent_pressure_planned_contact_values, list_of(:number)
  field :contact_intent_pressure_planned_downlink_values_mb, list_of(:number)
  field :contact_intent_pressure_policy_bundle_ids, list_of(:stable_id)
  field :contact_intent_pressure_policy_classifications, list_of(:string)
  field :contact_intent_pressure_required_contact_values, list_of(:number)
  field :contact_intent_pressure_required_downlink_values_mb, list_of(:number)
  field :contact_intent_pressure_required_operator_actions, list_of(:string)
  field :contact_intent_pressure_risk_types, list_of(:string)
  field :contact_intent_pressure_source_activity_ids, list_of(:stable_id)
  field :contact_intent_pressure_source_window_ids, list_of(:stable_id)
  field :contact_intent_pressure_start_values_s, list_of(:number)
  field :contact_intent_pressure_station_availabilities, list_of(:string)
  field :contact_intent_pressure_station_calendar_directions, list_of(:string)
  field :contact_intent_pressure_station_calendar_entry_ids, list_of(:stable_id)
  field :contact_intent_pressure_station_calendar_provider_entry_ids, list_of(:stable_id)
  field :contact_intent_pressure_station_calendar_provider_ids, list_of(:stable_id)
  field :contact_intent_pressure_station_calendar_statuses, list_of(:string)
  field :contact_intent_pressure_station_calendar_trust_boundary_statuses, list_of(:string)
  field :contact_intent_pressure_station_contention_statuses, list_of(:string)
  field :contact_intent_pressure_station_reservation_ids, list_of(:stable_id)
  field :contact_intent_pressure_station_reservation_match_statuses, list_of(:string)
  field :contact_intent_pressure_station_reservation_statuses, list_of(:string)
  field :contact_intent_pressure_station_reserved_by, list_of(:string)
  field :contact_intent_pressure_timeline_ids, list_of(:stable_id)
  field :contact_intent_pressure_trust_boundaries, list_of(:string)
  field :contact_result, :string
  field :contact_results, list_of(:string)
  field :contention_group_id, :stable_id
  field :current_freshness_count, :integer, min: 0
  field :data_rate_delta_mbps, :number
  field :data_rate_mb_s, :number
  field :data_rate_mbps, :number
  field :default_required_capacity_fraction, :number, min: 0.0, max: 1.0
  field :deferred_contact_ids, list_of(:string)

  field :deferred_contact_priorities, list_of(:object) do
    field :contact_id, :stable_id
    field :priority, :number
    field :priority_source, :string
  end

  field :degraded, :boolean
  field :degraded_match_status, :string
  field :delivered_rate_mb_s, :number
  field :delivered_rate_mbps, :number
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_impact_row_count, :integer, min: 0
  field :dependency_impact_scope, enum(["source", "replacement"])
  field :dependency_impact_status, :string
  field :dependency_timeline_ids, list_of(:stable_id)
  field :dependent_activity_count, :integer, min: 0
  field :dependent_activity_ids, list_of(:stable_id)
  field :dependent_timeline_ids, list_of(:stable_id)
  field :derivation_reasons, list_of(:string)
  field :downlink_capacity_mb, :number
  field :downlink_count, :integer, min: 0
  field :downlink_rate_mb_s, :number
  field :downlink_rate_mbps, :number
  field :downstream_invalidation_status, enum(["clear", "invalidated"])
  field :downstream_product_ids, list_of(:stable_id)
  field :eb_no_db, :number
  field :eb_no_delta_db, :number
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :effective_activity_count, :integer, min: 0
  field :escalation_level, :string
  field :escalation_queue, :string
  field :escalation_role, :string
  field :estimated_downlink_mb, :number
  field :estimated_storage_produced_mb, :number
  field :evidence, nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Evidence)
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :feedback_scope, :string
  field :feedback_scopes, list_of(:string)
  field :feedback_source, :string
  field :feedback_sources, list_of(:string)
  field :feedback_weight, :number, min: 0.0
  field :feedback_weight_source, :string
  field :first_resource_pressure_activity_id, :stable_id
  field :first_resource_pressure_activity_type, :string
  field :first_resource_pressure_kind, :string
  field :first_resource_pressure_starts_at_s, :number
  field :first_resource_pressure_station_calendar_provider_entry_id, :stable_id
  field :first_resource_pressure_station_calendar_provider_id, :stable_id
  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :frequency_band, :string
  field :frequency_band_match_status, :string
  field :freshness_status_counts, map_of(integer(min: 0))
  field :fuel_margin, :number
  field :gate_count, :integer, min: 0
  field :gates, list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Gates))
  field :ground_station_id, :stable_id
  field :has_cadence_import, :boolean
  field :ignored_activity_count, :integer, min: 0
  field :ignored_activity_ids, list_of(:stable_id)
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_score_delta, :number
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :image_quality_status_match_status, :string
  field :impacted_dependency_activity_ids, list_of(:stable_id)
  field :impacted_dependency_timeline_ids, list_of(:stable_id)
  field :impacted_exclusive_with_activity_ids, list_of(:stable_id)
  field :impacted_exclusive_with_timeline_ids, list_of(:stable_id)
  field :impacted_source_activity_ids, list_of(:stable_id)
  field :impacted_source_timeline_ids, list_of(:stable_id)

  field :import_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :import_classification, enum(["importable", "review_only", "analysis_only", "blocked"])
  field :import_side, :string
  field :import_status_counts, map_of(integer(min: 0))
  field :instrument_id, :stable_id
  field :instrument_ids, list_of(:stable_id)
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_reason, :string
  field :invalid_cadence_import_count, :integer, min: 0
  field :invalidated_downstream_product_ids, list_of(:stable_id)
  field :latency_objective, :boolean
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_match_status, :string
  field :lighting_condition_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :lighting_detail_model, :string
  field :link_capacity_pressure_actual_downlink_completion_ratio_values, list_of(:number)
  field :link_capacity_pressure_actual_downlink_requirement_statuses, list_of(:string)
  field :link_capacity_pressure_actual_downlink_shortfall_values_mb, list_of(:number)
  field :link_capacity_pressure_actual_throughput_values_mb, list_of(:number)
  field :link_capacity_pressure_derivation_reasons, list_of(:string)
  field :link_capacity_pressure_downlink_completion_sources, list_of(:string)
  field :link_capacity_pressure_downlink_demand_sources, list_of(:string)
  field :link_capacity_pressure_downlink_requirement_statuses, list_of(:string)
  field :link_capacity_pressure_end_values_s, list_of(:number)
  field :link_capacity_pressure_feedback_scopes, list_of(:string)
  field :link_capacity_pressure_feedback_sources, list_of(:string)
  field :link_capacity_pressure_ground_station_ids, list_of(:stable_id)
  field :link_capacity_pressure_planned_contact_values, list_of(:number)
  field :link_capacity_pressure_planned_downlink_values_mb, list_of(:number)
  field :link_capacity_pressure_required_contact_values, list_of(:number)
  field :link_capacity_pressure_required_downlink_values_mb, list_of(:number)
  field :link_capacity_pressure_risk_types, list_of(:string)
  field :link_capacity_pressure_selected_capacity_adjusted_throughput_values_mb, list_of(:number)
  field :link_capacity_pressure_selected_downlink_shortfall_values_mb, list_of(:number)
  field :link_capacity_pressure_source_activity_ids, list_of(:stable_id)
  field :link_capacity_pressure_source_window_ids, list_of(:stable_id)
  field :link_capacity_pressure_start_values_s, list_of(:number)
  field :link_capacity_pressure_trust_boundaries, list_of(:string)
  field :link_margin_db, :number
  field :link_margin_delta_db, :number
  field :link_protocol, :string
  field :link_protocol_match_status, :string
  field :link_quality_status, :string
  field :maneuver_result, :string
  field :maneuver_success, :boolean
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string
  field :manifest_review_required_count, :integer, min: 0
  field :max_latency_s, :number
  field :max_operating_temperature_c, :number
  field :min_operating_temperature_c, :number
  field :missed_downlink_activity_id, :stable_id
  field :missed_downlink_activity_ids, list_of(:stable_id)
  field :missing_import_count, :integer, min: 0
  field :mode, :string
  field :mode_match_status, :string
  field :modulation, :string
  field :modulation_match_status, :string
  field :net_battery_energy_delta_wh, :number
  field :objective_id, :stable_id
  field :objective_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_allowed_scenario_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_blur_score_values, list_of(:number)
  field :objective_satisfaction_pressure_branch_ids, list_of(:stable_id)

  field :objective_satisfaction_pressure_candidate_window_maps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :objective_satisfaction_pressure_cloud_cover_fraction_values, list_of(:number)
  field :objective_satisfaction_pressure_collection_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_contact_results, list_of(:string)
  field :objective_satisfaction_pressure_coverage_objective_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_derivation_reasons, list_of(:string)
  field :objective_satisfaction_pressure_downlink_completion_sources, list_of(:string)
  field :objective_satisfaction_pressure_downlink_demand_sources, list_of(:string)
  field :objective_satisfaction_pressure_end_values_s, list_of(:number)
  field :objective_satisfaction_pressure_feedback_scopes, list_of(:string)
  field :objective_satisfaction_pressure_feedback_sources, list_of(:string)
  field :objective_satisfaction_pressure_ground_station_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_image_quality_score_values, list_of(:number)
  field :objective_satisfaction_pressure_image_quality_sources, list_of(:string)
  field :objective_satisfaction_pressure_image_quality_statuses, list_of(:string)
  field :objective_satisfaction_pressure_instrument_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_latency_objective_values, list_of(:boolean)
  field :objective_satisfaction_pressure_latitude_values_deg, list_of(:number)
  field :objective_satisfaction_pressure_longitude_values_deg, list_of(:number)
  field :objective_satisfaction_pressure_max_latency_values_s, list_of(:number)
  field :objective_satisfaction_pressure_minimum_elevation_values_deg, list_of(:number)
  field :objective_satisfaction_pressure_missed_downlink_activity_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_objective_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_objective_statuses, list_of(:string)
  field :objective_satisfaction_pressure_objective_types, list_of(:string)
  field :objective_satisfaction_pressure_observation_success_factor_values, list_of(:number)
  field :objective_satisfaction_pressure_payload_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_planned_contact_values, list_of(:number)
  field :objective_satisfaction_pressure_planned_downlink_values_mb, list_of(:number)
  field :objective_satisfaction_pressure_planned_latency_values_s, list_of(:number)
  field :objective_satisfaction_pressure_planned_observation_values, list_of(:number)
  field :objective_satisfaction_pressure_priorities, list_of(:number)
  field :objective_satisfaction_pressure_product_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_quality_feedback_sources, list_of(:string)
  field :objective_satisfaction_pressure_realized_statuses, list_of(:string)
  field :objective_satisfaction_pressure_required_contact_values, list_of(:number)
  field :objective_satisfaction_pressure_required_downlink_values_mb, list_of(:number)
  field :objective_satisfaction_pressure_required_observation_values, list_of(:number)
  field :objective_satisfaction_pressure_risk_types, list_of(:string)
  field :objective_satisfaction_pressure_scenario_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_source_activity_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_source_objective_statuses, list_of(:string)
  field :objective_satisfaction_pressure_spacecraft_constraint_maps, list_of(:stable_id)
  field :objective_satisfaction_pressure_spacecraft_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_start_values_s, list_of(:number)
  field :objective_satisfaction_pressure_target_ids, list_of(:stable_id)
  field :objective_satisfaction_pressure_trust_boundaries, list_of(:string)
  field :objective_status, :string
  field :objective_statuses, list_of(:string)
  field :objective_tradeoff_pressure_branch_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_collection_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_derivation_reasons, list_of(:string)
  field :objective_tradeoff_pressure_end_values_s, list_of(:number)
  field :objective_tradeoff_pressure_feedback_scopes, list_of(:string)
  field :objective_tradeoff_pressure_feedback_sources, list_of(:string)
  field :objective_tradeoff_pressure_ground_station_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_instrument_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_latency_objective_values, list_of(:boolean)
  field :objective_tradeoff_pressure_latitude_values_deg, list_of(:number)
  field :objective_tradeoff_pressure_longitude_values_deg, list_of(:number)
  field :objective_tradeoff_pressure_max_latency_values_s, list_of(:number)
  field :objective_tradeoff_pressure_minimum_elevation_values_deg, list_of(:number)
  field :objective_tradeoff_pressure_objective_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_objective_types, list_of(:string)
  field :objective_tradeoff_pressure_payload_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_planned_contact_values, list_of(:number)
  field :objective_tradeoff_pressure_planned_downlink_values_mb, list_of(:number)
  field :objective_tradeoff_pressure_planned_latency_values_s, list_of(:number)
  field :objective_tradeoff_pressure_planned_observation_values, list_of(:number)
  field :objective_tradeoff_pressure_priorities, list_of(:number)
  field :objective_tradeoff_pressure_product_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_required_contact_values, list_of(:number)
  field :objective_tradeoff_pressure_required_downlink_values_mb, list_of(:number)
  field :objective_tradeoff_pressure_required_observation_values, list_of(:number)
  field :objective_tradeoff_pressure_risk_types, list_of(:string)
  field :objective_tradeoff_pressure_scenario_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_score_delta_from_selected_values, list_of(:number)
  field :objective_tradeoff_pressure_score_term_maps, list_of(map_of(:number))
  field :objective_tradeoff_pressure_score_values, list_of(:number)
  field :objective_tradeoff_pressure_source_activity_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_start_values_s, list_of(:number)
  field :objective_tradeoff_pressure_target_ids, list_of(:stable_id)
  field :objective_tradeoff_pressure_trust_boundaries, list_of(:string)
  field :objective_type, :string
  field :objective_types, list_of(:string)
  field :observation_count, :integer, min: 0

  field :operational_readiness_status,
        enum(["passed", "review_required", "analysis_only", "blocked"])

  field :operator_training_requirement_count, :integer, min: 0
  field :operator_training_requirement_counts, map_of(integer(min: 0))
  field :pack_status, :string
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :passed_gate_count, :integer, min: 0
  field :payload_available, :boolean
  field :payload_available_match_status, :string
  field :payload_id, :stable_id
  field :payload_ids, list_of(:stable_id)
  field :peak_battery_overuse_wh, :number
  field :peak_downlink_shortfall_mb, :number
  field :peak_storage_overflow_mb, :number
  field :peak_unused_downlink_capacity_mb, :number
  field :pitch_delta_deg, :number
  field :planned_antenna_available, :boolean
  field :planned_attitude_mode, :string
  field :planned_attitude_target_id, :stable_id
  field :planned_bit_error_rate, :number, min: 0.0, max: 1.0
  field :planned_blur_score, :number, min: 0.0, max: 1.0
  field :planned_carrier_lock, :boolean
  field :planned_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :planned_coding_scheme, :string
  field :planned_command_authority_status, :string
  field :planned_command_authorized, :boolean
  field :planned_command_safety_checked, :boolean
  field :planned_command_safety_status, :string
  field :planned_contacts, :number
  field :planned_data_rate_mbps, :number
  field :planned_degraded, :boolean
  field :planned_downlink_mb, :number
  field :planned_eb_no_db, :number
  field :planned_eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :planned_eclipse_overlap_s, :number
  field :planned_frame_loss_rate, :number, min: 0.0, max: 1.0
  field :planned_frequency_band, :string
  field :planned_image_quality_score, :number, min: 0.0, max: 1.0
  field :planned_image_quality_status, :string
  field :planned_latency_s, :number
  field :planned_lighting_condition, :string
  field :planned_link_margin_db, :number
  field :planned_link_protocol, :string
  field :planned_link_quality_status, :string
  field :planned_mode, :string
  field :planned_modulation, :string
  field :planned_packet_loss_rate, :number, min: 0.0, max: 1.0
  field :planned_payload_available, :boolean
  field :planned_pitch_deg, :number
  field :planned_polarization, :string
  field :planned_required_authority, :string
  field :planned_roll_deg, :number
  field :planned_snr_db, :number
  field :planned_spacecraft_available, :boolean
  field :planned_symbol_lock, :boolean
  field :planned_temperature_c, :number
  field :planned_yaw_deg, :number
  field :polarization, :string
  field :polarization_match_status, :string
  field :policy_bundle_id, :stable_id
  field :power_margin, :number
  field :precondition_status, enum(["blocked", "clear", "review_required"])

  field :preconditions, list_of(:object) do
    field :type,
          :string,
          required: true

    field :status, enum(["blocked", "clear", "review_required"]), required: true
    field :field, :string, required: true
    field :reason, :string, required: true
    field :value, :json_term, schema: %{"type" => ["string", "number", "boolean", "object"]}
  end

  field :priority_field_evidence_counts, map_of(integer(min: 0))
  field :priority_fields_without_numeric_evidence, list_of(:string)
  field :priority_fields_without_numeric_evidence_count, :integer, min: 0
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :projected_battery_overuse_wh, :number
  field :projected_downlink_margin, :number
  field :projected_downlink_shortfall_mb, :number
  field :projected_storage_margin, :number
  field :projected_storage_overflow_mb, :number
  field :projected_storage_used_mb, :number

  field :provider_reservation_request_assumption_maps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :provider_reservation_request_contact_ids, list_of(:stable_id)
  field :provider_reservation_request_directions, list_of(:string)
  field :provider_reservation_request_feedback_scopes, list_of(:string)
  field :provider_reservation_request_feedback_sources, list_of(:string)
  field :provider_reservation_request_ground_station_ids, list_of(:stable_id)
  field :provider_reservation_request_required_operator_actions, list_of(:string)
  field :provider_reservation_request_row_scopes, list_of(:string)
  field :provider_reservation_request_source_activity_ids, list_of(:stable_id)
  field :provider_reservation_request_station_reservation_expiration_statuses, list_of(:string)
  field :provider_reservation_request_station_reservation_ids, list_of(:stable_id)
  field :provider_reservation_request_station_reservation_match_statuses, list_of(:string)
  field :provider_reservation_request_station_reservation_statuses, list_of(:string)
  field :provider_reservation_request_station_reserved_by, list_of(:string)
  field :provider_reservation_request_statuses, list_of(:string)
  field :provider_reservation_request_trust_boundaries, list_of(:string)
  field :publication_authority, :stable_id
  field :publication_id, :stable_id
  field :publication_sequence, :integer, min: 0

  field :publication_status,
        enum(["published", "published_with_downstream_invalidations", "review_required"])

  field :readiness_gate_classification,
        enum(["importable", "review_only", "analysis_only", "blocked"])

  field :readiness_gate_id, :string
  field :readiness_gate_reason, :string
  field :readiness_gate_status, enum(["passed", "review_required", "analysis_only", "blocked"])
  field :readiness_level, enum(["import_eligible", "operator_review", "analysis_only", "blocked"])
  field :ready_for_import_count, :integer, min: 0

  field :realized_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :realized_antenna_available, :boolean
  field :realized_attitude_mode, :string
  field :realized_attitude_target_id, :stable_id
  field :realized_bit_error_rate, :number, min: 0.0, max: 1.0
  field :realized_blur_score, :number, min: 0.0, max: 1.0
  field :realized_carrier_lock, :boolean
  field :realized_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :realized_coding_scheme, :string
  field :realized_command_authority_status, :string
  field :realized_command_authorized, :boolean
  field :realized_command_safety_checked, :boolean
  field :realized_command_safety_status, :string
  field :realized_data_rate_mbps, :number
  field :realized_degraded, :boolean
  field :realized_eb_no_db, :number
  field :realized_eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :realized_eclipse_overlap_s, :number
  field :realized_frame_loss_rate, :number, min: 0.0, max: 1.0
  field :realized_frequency_band, :string
  field :realized_image_quality_score, :number, min: 0.0, max: 1.0
  field :realized_image_quality_status, :string
  field :realized_lighting_condition, :string
  field :realized_link_margin_db, :number
  field :realized_link_protocol, :string
  field :realized_link_quality_status, :string
  field :realized_mode, :string
  field :realized_modulation, :string
  field :realized_packet_loss_rate, :number, min: 0.0, max: 1.0
  field :realized_payload_available, :boolean
  field :realized_pitch_deg, :number
  field :realized_polarization, :string
  field :realized_required_authority, :string
  field :realized_roll_deg, :number
  field :realized_snr_db, :number
  field :realized_spacecraft_available, :boolean
  field :realized_status, :string
  field :realized_statuses, list_of(:string)
  field :realized_symbol_lock, :boolean
  field :realized_yaw_deg, :number
  field :reason, :string
  field :received_rate_mb_s, :number
  field :received_rate_mbps, :number
  field :repair_action, :string

  field :replacement_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :replacement_activity_id, :stable_id

  field :replacement_cadence_import_status,
        enum(["invalid", "missing", "not_applicable", "present"])

  field :replacement_candidate_id, :stable_id
  field :replacement_dependent_activity_count, :integer, min: 0
  field :replacement_dependent_activity_ids, list_of(:stable_id)
  field :replacement_dependent_timeline_ids, list_of(:stable_id)

  field :replacement_source_window,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.SourceWindow)

  field :replacement_source_window_id, :stable_id

  field :replacement_source_window_lineage,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ReplacementSourceWindowLineage
        )

  field :replacement_source_window_type, :string
  field :replacement_timeline_id, :stable_id

  field :replacement_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :requested_priority_fields, list_of(:string)
  field :required_authority, :string
  field :required_authority_match_status, :string
  field :required_certification_ids, list_of(:string)
  field :required_contacts, :number
  field :required_downlink_mb, :number
  field :required_operator_action, :string
  field :required_operator_roles, list_of(:string)
  field :required_qualification_ids, list_of(:string)
  field :required_training_ids, list_of(:string)
  field :requirement_type, :string
  field :resolution_priority_fields, list_of(:string)
  field :resource_availability_pressure_count, :integer, min: 0
  field :resource_availability_reason_counts, map_of(integer(min: 0))
  field :resource_availability_reason_ids, list_of(:string)
  field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id))
  field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id))
  field :resource_blocking_dimension_counts, map_of(integer(min: 0))
  field :resource_flow_count, :integer, min: 0
  field :resource_source_quality, :string
  field :resource_source_quality_counts, map_of(integer(min: 0))
  field :resource_trust_boundary_status, :string
  field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :review_gate_count, :integer, min: 0
  field :review_precondition_count, :integer, min: 0
  field :review_precondition_types, list_of(:string)
  field :review_queue, :string
  field :review_queue_key, :string
  field :review_timeline_ids, list_of(:stable_id)
  field :roll_delta_deg, :number
  field :rule_id, :stable_id
  field :schema_validation_error_count, :integer, min: 0
  field :schema_validation_fail_count, :integer, min: 0
  field :schema_validation_pass_count, :integer, min: 0
  field :schema_validation_remediation_count, :integer, min: 0
  field :schema_validation_status_counts, map_of(integer(min: 0))
  field :schema_validation_warning_count, :integer, min: 0
  field :score_term_pressure_branch_ids, list_of(:stable_id)
  field :score_term_pressure_collection_ids, list_of(:stable_id)
  field :score_term_pressure_derivation_reasons, list_of(:string)
  field :score_term_pressure_downlink_completion_sources, list_of(:string)
  field :score_term_pressure_downlink_demand_sources, list_of(:string)
  field :score_term_pressure_end_values_s, list_of(:number)
  field :score_term_pressure_feedback_scopes, list_of(:string)
  field :score_term_pressure_feedback_sources, list_of(:string)
  field :score_term_pressure_ground_station_ids, list_of(:stable_id)
  field :score_term_pressure_instrument_ids, list_of(:stable_id)
  field :score_term_pressure_keys, list_of(:string)
  field :score_term_pressure_latency_objective_values, list_of(:boolean)
  field :score_term_pressure_latitude_values_deg, list_of(:number)
  field :score_term_pressure_longitude_values_deg, list_of(:number)
  field :score_term_pressure_max_latency_values_s, list_of(:number)
  field :score_term_pressure_minimum_elevation_values_deg, list_of(:number)
  field :score_term_pressure_objective_ids, list_of(:stable_id)
  field :score_term_pressure_objective_types, list_of(:string)
  field :score_term_pressure_payload_ids, list_of(:stable_id)
  field :score_term_pressure_planned_contact_values, list_of(:number)
  field :score_term_pressure_planned_downlink_values_mb, list_of(:number)
  field :score_term_pressure_planned_latency_values_s, list_of(:number)
  field :score_term_pressure_planned_observation_values, list_of(:number)
  field :score_term_pressure_priorities, list_of(:number)
  field :score_term_pressure_product_ids, list_of(:stable_id)
  field :score_term_pressure_required_contact_values, list_of(:number)
  field :score_term_pressure_required_downlink_values_mb, list_of(:number)
  field :score_term_pressure_required_observation_values, list_of(:number)
  field :score_term_pressure_risk_types, list_of(:string)
  field :score_term_pressure_scenario_ids, list_of(:stable_id)
  field :score_term_pressure_score_term_maps, list_of(map_of(:number))
  field :score_term_pressure_source_activity_ids, list_of(:stable_id)
  field :score_term_pressure_start_values_s, list_of(:number)
  field :score_term_pressure_target_ids, list_of(:stable_id)
  field :score_term_pressure_timeline_score_values, list_of(:number)
  field :score_term_pressure_trust_boundaries, list_of(:string)
  field :score_term_pressure_values, list_of(:number)
  field :selected_activity, :map, schema: %{"additionalProperties" => true}
  field :selected_activity_source, :string
  field :selected_contact_id, :string
  field :selected_contact_ids, list_of(:string)
  field :selected_dependency_cycle_activity_ids, list_of(:stable_id)
  field :selected_dependency_cycle_timeline_ids, list_of(:stable_id)
  field :selected_dependency_order_violation_activity_ids, list_of(:stable_id)
  field :selected_dependency_order_violation_timeline_ids, list_of(:stable_id)
  field :selected_duplicate_dependency_activity_ids, list_of(:stable_id)
  field :selected_duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :selected_duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :selected_duplicate_exclusivity_timeline_ids, list_of(:stable_id)
  field :selected_exclusivity_violation_activity_ids, list_of(:stable_id)
  field :selected_exclusivity_violation_group, :string
  field :selected_exclusivity_violation_timeline_ids, list_of(:stable_id)
  field :selected_missing_dependency_activity_ids, list_of(:stable_id)
  field :selected_missing_dependency_timeline_ids, list_of(:stable_id)
  field :selected_priority, :number
  field :selected_priority_source, :string
  field :selected_self_dependency_activity_ids, list_of(:stable_id)
  field :selected_self_dependency_timeline_ids, list_of(:stable_id)
  field :selected_timeline_integrity_issue_count, :integer, min: 0

  field :selected_timeline_integrity_issue_types,
        list_of(
          enum([
            "dependency_cycle",
            "dependency_order_violation",
            "duplicate_dependency_activity",
            "duplicate_dependency_timeline",
            "duplicate_exclusivity_activity",
            "duplicate_exclusivity_timeline",
            "exclusivity_group_overlap",
            "exclusivity_overlap",
            "invalid_activity_input",
            "missing_dependency_activity",
            "missing_dependency_timeline",
            "self_dependency_activity",
            "self_dependency_timeline"
          ])
        )

  field :selected_timeline_integrity_issues, list_of(:map)
  field :selected_timeline_integrity_status, :string

  field :semantic_change_details, list_of(:object) do
    field :field, :string, required: true
    field :reason, :string, required: true

    field :prior_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :refreshed_value, :json_term,
      required: true,
      schema: %{
        "anyOf" => [
          %{"type" => "string"},
          %{"type" => "number"},
          %{"type" => "integer"},
          %{"type" => "boolean"},
          %{"type" => "array"},
          %{"type" => "object"},
          %{"type" => "null"}
        ]
      }

    field :prior_path, :string
    field :refreshed_path, :string
  end

  field :sla_s, :number
  field :snr_db, :number
  field :snr_delta_db, :number
  field :source, :string

  field :source_activity_context,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)

  field :source_activity_id, :stable_id
  field :source_activity_ids, list_of(:stable_id)
  field :source_artifact_id, :stable_id
  field :source_artifact_type, :string, min: 1

  field :source_branch_comparison,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceBranchComparison)

  field :source_cadence_import_status, enum(["invalid", "missing", "not_applicable", "present"])

  field :source_candidate_rejection,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCandidateRejection)

  field :source_command_window,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_contact_suppression,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_contention_group,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_delta,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_dependent_activity_count, :integer, min: 0
  field :source_dependent_activity_ids, list_of(:stable_id)
  field :source_dependent_timeline_ids, list_of(:stable_id)

  field :source_execution_report,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceExecutionReport)

  field :source_feedback,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_freshness_report,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceFreshnessReport)

  field :source_invalid_contact_input,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_link_capacity,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_maneuver_review,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_objective_status, :string
  field :source_objective_statuses, list_of(:string)

  field :source_operational_readiness_gate,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Gates)

  field :source_operational_readiness_report,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceOperationalReadinessReport
        )

  field :source_operational_timeline,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceOperationalTimeline)

  field :source_policy_decision,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourcePolicyDecision)

  field :source_policy_escalation,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Escalations)

  field :source_quality_gate_report,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceQualityGateReport)

  field :source_quality_gate_row,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceQualityGateRow)

  field :source_ranking_comparison,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_refresh_budget_report,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_requirement,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_resource_projection,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_resource_projection_flow_summary,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_resource_suppression,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_review_action, :string
  field :source_review_queue, :string
  field :source_review_queue_key, :string

  field :source_review_row,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceReviewRow)

  field :source_review_row_id, :stable_id

  field :source_review_type,
        enum([
          "contact_contention_recommendation",
          "contact_contention_review",
          "operational_timeline_review",
          "command_window_review",
          "station_calendar_review",
          "station_reservation_review",
          "link_capacity_review",
          "contact_allocation_review",
          "contact_allocation_capacity_pack_review",
          "contact_intent_review",
          "candidate_rejection_review",
          "provider_counteroffer_review",
          "candidate_diff_review",
          "freshness_review",
          "refresh_budget_review",
          "model_acceptance_review",
          "validation_safety_case_review",
          "contact_suppression",
          "realized_feedback",
          "timeline_diff_review",
          "timeline_dependency_impact_review",
          "timeline_publication_review",
          "timeline_activity_precondition_review",
          "timeline_lifecycle_state_review",
          "timeline_preservation_review",
          "timeline_integrity_review",
          "maneuver_review",
          "plan_delta_review",
          "timeline_protection",
          "approval_requirement",
          "policy_escalation",
          "resource_projection_review",
          "resource_suppression",
          "warning",
          "risk_explanation",
          "strategy_recommendation",
          "strategy_tradeoff",
          "local_search_review",
          "score_term_review",
          "objective_tradeoff_review",
          "ranking_comparison_review",
          "pareto_frontier_review",
          "constraint_review",
          "objective_satisfaction_review",
          "schema_validation_review",
          "execution_review",
          "operational_readiness_review",
          "quality_gate_review",
          "proposed_contact",
          "strategy_branch_comparison"
        ])

  field :source_schema_validation_report,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceSchemaValidationReport)

  field :source_station_calendar_review,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_station_reservation_hold_import_readiness_summaries, list_of(:object) do
    field :model, :string,
      required: true,
      const: "artifact_only_station_reservation_hold_import_readiness_summary"

    field :source_artifact_type, enum(["station_reservation_report.v1"]), required: true
    field :source, :string, required: true
    field :reservation_hold_count, :integer, required: true, min: 0
    field :import_readiness_status, enum(["clear", "review_required"]), required: true
    field :import_classification, enum(["not_applicable", "review_only"]), required: true
  end

  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :source_target_id, :stable_id

  field :source_timeline_activity_precondition_summary,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineActivityPreconditionSummary
        )

  field :source_timeline_activity_state,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineActivityState)

  field :source_timeline_application,
        nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Applications)

  field :source_timeline_dependency_impact,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDependencyImpact
        )

  field :source_timeline_diff,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCommandWindow)

  field :source_timeline_diff_summary,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineDiffSummary)

  field :source_timeline_id, :stable_id

  field :source_timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :source_timeline_integrity,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceOperationalTimeline)

  field :source_timeline_lifecycle_state,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineLifecycleState)

  field :source_timeline_preservation,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelinePreservation)

  field :source_timeline_protection,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineProtection)

  field :source_timeline_publication_summary,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelinePublicationSummary
        )

  field :source_timeline_transition_application_summary,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineTransitionApplicationSummary
        )

  field :source_window, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.SourceWindow)
  field :source_window_id, :stable_id

  field :source_window_lineage,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ReplacementSourceWindowLineage
        )

  field :source_window_type, :string
  field :spacecraft_available, :boolean
  field :spacecraft_available_match_status, :string
  field :spacecraft_id, :stable_id
  field :stale_freshness_count, :integer, min: 0
  field :starting_downlink_margin, :number
  field :starting_storage_margin, :number
  field :starting_storage_used_mb, :number
  field :station_availability_reason_counts, map_of(integer(min: 0))
  field :station_availability_reason_ids, list_of(:string)
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_ambiguous, :boolean
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_overlap_count, :integer, min: 0
  field :station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_capacity_fraction_values, list_of(number(min: 0.0, max: 1.0))
  field :station_calendar_pressure_derivation_reasons, list_of(:string)
  field :station_calendar_pressure_end_values_s, list_of(:number)
  field :station_calendar_pressure_feedback_scopes, list_of(:string)
  field :station_calendar_pressure_feedback_sources, list_of(:string)
  field :station_calendar_pressure_ground_station_ids, list_of(:stable_id)
  field :station_calendar_pressure_provider_calendar_contention_availabilities, list_of(:string)
  field :station_calendar_pressure_provider_calendar_contention_directions, list_of(:string)
  field :station_calendar_pressure_provider_calendar_contention_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_provider_calendar_contention_group_ids, list_of(:stable_id)

  field :station_calendar_pressure_provider_calendar_contention_overlap_pairs, list_of(:object) do
    field :left_entry_id, :stable_id, required: true
    field :right_entry_id, :stable_id, required: true
    field :overlap_starts_at_s, :number, required: true
    field :overlap_ends_at_s, :number, required: true
    field :overlap_duration_s, :number, required: true
  end

  field :station_calendar_pressure_provider_calendar_contention_provider_entry_ids,
        list_of(:string)

  field :station_calendar_pressure_provider_calendar_contention_provider_ids, list_of(:stable_id)

  field :station_calendar_pressure_provider_calendar_contention_reservation_ids,
        list_of(:stable_id)

  field :station_calendar_pressure_provider_calendar_contention_reservation_statuses,
        list_of(:string)

  field :station_calendar_pressure_provider_calendar_contention_reserved_by, list_of(:string)
  field :station_calendar_pressure_provider_calendar_contention_statuses, list_of(:string)

  field :station_calendar_pressure_provider_calendar_contention_trust_boundary_statuses,
        list_of(:string)

  field :station_calendar_pressure_required_operator_actions, list_of(:string)
  field :station_calendar_pressure_risk_types, list_of(:string)
  field :station_calendar_pressure_start_values_s, list_of(:number)
  field :station_calendar_pressure_station_availabilities, list_of(:string)

  field :station_calendar_pressure_station_calendar_ambiguous_entry_count_values,
        list_of(integer(min: 0))

  field :station_calendar_pressure_station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_calendar_directions, list_of(:string)
  field :station_calendar_pressure_station_calendar_entry_ambiguous_values, list_of(:boolean)
  field :station_calendar_pressure_station_calendar_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_pressure_station_calendar_overlap_count_values, list_of(integer(min: 0))
  field :station_calendar_pressure_station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_calendar_provider_entry_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_calendar_provider_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_calendar_reservation_ids, list_of(:stable_id)

  field :station_calendar_pressure_station_calendar_reservation_overlap_count_values,
        list_of(integer(min: 0))

  field :station_calendar_pressure_station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_pressure_station_calendar_reserved_by, list_of(:string)
  field :station_calendar_pressure_station_calendar_statuses, list_of(:string)
  field :station_calendar_pressure_station_calendar_trust_boundary_statuses, list_of(:string)
  field :station_calendar_pressure_station_contention_statuses, list_of(:string)
  field :station_calendar_pressure_station_reservation_expiration_statuses, list_of(:string)
  field :station_calendar_pressure_station_reservation_expires_at_values_s, list_of(:number)
  field :station_calendar_pressure_station_reservation_ids, list_of(:stable_id)
  field :station_calendar_pressure_station_reservation_match_statuses, list_of(:string)
  field :station_calendar_pressure_station_reservation_statuses, list_of(:string)
  field :station_calendar_pressure_station_reserved_by, list_of(:string)
  field :station_calendar_pressure_trust_boundaries, list_of(:string)
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_reservation_expires_at_s, list_of(:number)
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_trust_boundary_status, :string
  field :station_reservation_conflict_contact_ids, list_of(:stable_id)
  field :station_reservation_conflict_derivation_reasons, list_of(:string)
  field :station_reservation_conflict_expiration_statuses, list_of(:string)
  field :station_reservation_conflict_expires_at_values_s, list_of(:number)
  field :station_reservation_conflict_feedback_scopes, list_of(:string)
  field :station_reservation_conflict_feedback_sources, list_of(:string)
  field :station_reservation_conflict_ground_station_ids, list_of(:stable_id)
  field :station_reservation_conflict_match_statuses, list_of(:string)
  field :station_reservation_conflict_reservation_ids, list_of(:stable_id)
  field :station_reservation_conflict_reserved_by, list_of(:string)
  field :station_reservation_conflict_source_activity_ids, list_of(:stable_id)
  field :station_reservation_conflict_statuses, list_of(:string)
  field :station_reservation_conflict_trust_boundaries, list_of(:string)

  field :station_reservation_expires_at_s, :json_term,
    schema: %{
      "anyOf" => [%{"type" => "number"}, %{"items" => %{"type" => "number"}, "type" => "array"}]
    }

  field :station_reservation_hold_cadence_write_values, list_of(:string)
  field :station_reservation_hold_contact_ids, list_of(:stable_id)
  field :station_reservation_hold_contact_ids_by_direction, list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_contact_ids_by_direction_and_ground_station_id,
        list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_contact_ids_by_expiration_status,
        list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_contact_ids_by_import_status,
        list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_count_values, list_of(integer(min: 0))
  field :station_reservation_hold_expiration_statuses, list_of(:string)
  field :station_reservation_hold_feedback_scopes, list_of(:string)
  field :station_reservation_hold_feedback_sources, list_of(:string)
  field :station_reservation_hold_ids, list_of(:stable_id)
  field :station_reservation_hold_ids_by_direction, list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_ids_by_direction_and_ground_station_id,
        list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_ids_by_import_status, list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_ids_by_required_import_action,
        list_of(map_of(list_of(:stable_id)))

  field :station_reservation_hold_import_classifications, list_of(:string)
  field :station_reservation_hold_import_execution_boundaries, list_of(:string)
  field :station_reservation_hold_import_readiness_source_artifact_types, list_of(:string)
  field :station_reservation_hold_import_readiness_sources, list_of(:string)
  field :station_reservation_hold_import_readiness_statuses, list_of(:string)
  field :station_reservation_hold_import_readiness_summary_models, list_of(:string)
  field :station_reservation_hold_import_status_count_maps, list_of(map_of(integer(min: 0)))
  field :station_reservation_hold_import_statuses, list_of(:string)
  field :station_reservation_hold_provider_write_values, list_of(:string)

  field :station_reservation_hold_required_import_action_count_maps,
        list_of(map_of(integer(min: 0)))

  field :station_reservation_hold_reservation_acceptance_values, list_of(:string)
  field :station_reservation_hold_trust_boundaries, list_of(:string)
  field :storage_capacity_mb, :number
  field :storage_limited_downlinked_mb, :number
  field :subject_id, :string
  field :supersedes_artifact_ids, list_of(:stable_id)
  field :symbol_lock, :boolean
  field :target_id, :stable_id
  field :target_ids, list_of(:stable_id)
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :target_priority_source, :string
  field :temperature_c, :number
  field :temperature_delta_c, :number
  field :thermal_confidence, :number, min: 0.0, max: 1.0
  field :thermal_margin_c, :number
  field :thermal_model, :string
  field :thermal_source, :string
  field :thermal_status, :string
  field :thermal_zone_id, :stable_id
  field :timeline_diff_changed_count, :integer, min: 0
  field :timeline_diff_review_required_count, :integer, min: 0
  field :timeline_diff_row_count, :integer, min: 0
  field :timeline_ids_by_changed_field, map_of(list_of(:stable_id))
  field :timeline_link, nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.TimelineLink)
  field :total_battery_energy_consumed_wh, :number
  field :total_battery_energy_generated_wh, :number
  field :trust_boundaries, list_of(:string)
  field :trust_boundary, :string
  field :unavailable_resource_reason_ids, list_of(:string)
  field :unknown_freshness_count, :integer, min: 0
  field :unused_capacity_fraction, :number, min: 0.0, max: 1.0
  field :unused_downlink_capacity_mb, :number
  field :used_capacity_fraction, :number, min: 0.0, max: 1.0
  field :warnings, list_of(:string)
  field :yaw_delta_deg, :number
end
