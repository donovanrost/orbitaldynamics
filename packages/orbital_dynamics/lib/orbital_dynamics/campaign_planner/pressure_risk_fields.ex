defmodule OrbitalDynamics.CampaignPlanner.PressureRiskFields do
  @moduledoc """
  The fields each kind of pressure indicator (and the recommendation risk context built from it)
  carries. One table: `fields(kind)` is the list of the kind's field names.
  """

  @fields [
    approval_boundary: ~w(
      approval_boundary approval_boundary_status approval_boundary_reason
      automation_boundary execution_boundary import_classification
      required_operator_action required_authority policy_bundle_id rule_id
      feedback_source feedback_scope feedback_key trust_boundary
    ),
    candidate_diff: ~w(
      contract source_report_count source_report_row_count source_report_paths
      retained_candidate_count new_candidate_count invalidated_candidate_count
      diff_reason_counts invalidated_reason_counts semantic_change_reason_counts
      candidate_diff_changed_field_counts candidate_diff_candidate_id_counts
      candidate_diff_ground_station_counts trust_boundary_status trust_boundaries
      branch_local_new_candidate_pressure branch_local_invalidated_candidate_pressure
      branch_local_semantic_change_pressure feedback_source feedback_scope assumptions
    ),
    candidate_rejection: ~w(
      candidate_id activity_id activity_type scenario_id target_id ground_station_id
      source_window_id source_window_type rejection_status primary_rejection_reason
      rejection_reasons violated_constraint required_margin actual_margin
      required_operator_action feedback_source feedback_scope feedback_key
      trust_boundary source_candidate_rejection
    ),
    capacity_pack: ~w(
      contact_id source_activity_id source_activity_ids ground_station_id
      capacity_pack_group_id capacity_pack_status capacity_pack_capacity_fraction
      capacity_pack_used_fraction capacity_pack_unused_fraction
      required_capacity_fraction required_capacity_fraction_source
      capacity_pack_contact_ids_by_direction
      capacity_pack_selected_contact_ids_by_direction
      capacity_pack_deferred_contact_ids_by_direction
      capacity_pack_required_capacity_fraction_by_direction
      capacity_pack_selected_required_capacity_fraction_by_direction
      capacity_pack_deferred_required_capacity_fraction_by_direction derivation_reasons
      feedback_source feedback_scope trust_boundary
    ),
    command_window: ~w(
      source_report_count source_report_row_count source_report_paths
      command_feedback_count input_keys direction_counts activity_ids_by_direction
      window_ids_by_direction direction_routing required_operator_action_counts
      trust_boundary_status trust_boundaries branch_local_command_feedback_pressure
      branch_local_command_window_action_pressure feedback_source feedback_scope
      assumptions
    ),
    maneuver_review: ~w(
      source_report_count source_report_row_count source_report_paths
      maneuver_success_feedback_count execution_uncertainty_declared_count
      execution_uncertainty_missing_count input_keys maneuver_id_counts
      required_operator_action_counts trust_boundary_status trust_boundaries
      branch_local_maneuver_feedback_pressure branch_local_maneuver_routing_pressure
      branch_local_maneuver_action_pressure branch_local_execution_uncertainty_pressure
      feedback_source feedback_scope assumptions
    ),
    objective_gap: ~w(
      contracts source_report_count source_report_row_count source_report_paths
      routed_gap_signal_count downlink_gap_row_count target_gap_row_count
      collection_latency_gap_row_count objective_satisfaction_gap_row_count
      objective_satisfaction_status_counts objective_satisfaction_objective_type_counts
      objective_tradeoff_downlink_gap_row_count objective_tradeoff_target_gap_row_count
      objective_tradeoff_collection_latency_gap_row_count
      score_term_downlink_gap_row_count score_term_target_gap_row_count
      score_term_collection_latency_gap_row_count score_term_key_counts
      ground_station_counts target_counts collection_counts source_activity_id_counts
      trust_boundary_status_counts trust_boundaries branch_local_downlink_gap_pressure
      branch_local_target_gap_pressure branch_local_collection_latency_gap_pressure
      branch_local_objective_status_pressure branch_local_score_term_pressure
      branch_local_routing_pressure feedback_source feedback_scope assumptions
    ),
    operational_feedback: ~w(
      activity_id scenario_id timeline_id source_activity_id replacement_activity_id
      source_activity_ids contact_success_factor observation_success_factor
      station_throughput_factor contact_result observation_result realized_status
      ground_station_id planned_ground_station_id realized_ground_station_id
      ground_station_match_status direction planned_direction realized_direction
      direction_match_status source_window_id planned_source_window_id
      realized_source_window_id source_window_match_status
      contact_identity_mismatch_fields target_id planned_target_id realized_target_id
      target_match_status collection_id collection_ids planned_collection_id
      realized_collection_id collection_match_status product_id product_ids
      planned_product_id planned_product_ids realized_product_id realized_product_ids
      product_match_status product_ids_match_status payload_id payload_ids
      planned_payload_id realized_payload_id payload_match_status instrument_id
      instrument_ids planned_instrument_id realized_instrument_id
      instrument_match_status observation_identity_mismatch_fields pointing_status
      pointing_error_deg attitude_status attitude_error_deg
      lighting_condition_match_status planned_lighting_condition
      realized_lighting_condition lighting_condition_detail lighting_condition_model
      lighting_detail_model lighting_confidence eclipse_overlap_fraction
      eclipse_overlap_s image_quality_score image_quality_status image_quality_source
      cloud_cover_fraction blur_score actual_throughput_mb estimated_throughput_mb
      starts_at_s ends_at_s changed_fields required_operator_action
      requires_operator_review status_transition transition_type transition_category
      transition_reason feedback_source feedback_scope feedback_key trust_boundary
      derivation_reasons
    ),
    operational_readiness: ~w(
      report_id source_artifact_type source_artifact_id readiness_level
      import_classification operational_readiness_status gate_count passed_gate_count
      review_gate_count analysis_gate_count blocked_gate_count readiness_gate_id
      readiness_gate_status readiness_gate_classification readiness_gate_reason
      analysis_mode analysis_mode_source required_operator_action feedback_source
      feedback_scope feedback_key trust_boundary operator_training_requirement_count
      operator_training_requirement_counts required_operator_roles required_training_ids
      required_certification_ids required_qualification_ids import_readiness_row_count
      ready_for_import_count manifest_review_required_count blocked_import_count
      missing_import_count invalid_scheduler_handoff_count current_freshness_count
      stale_freshness_count unknown_freshness_count freshness_status_counts
      freshness_status_ids import_status_counts import_status_ids
      scheduler_handoff_status_counts scheduler_handoff_status_ids freshness_review_required
      import_preparation_required import_blocked
      stale_or_unknown_freshness_quality_gate_row_ids
      import_preparation_quality_gate_row_ids blocked_import_quality_gate_row_ids
      schema_validation_row_count schema_validation_pass_count
      schema_validation_fail_count schema_validation_error_count
      schema_validation_warning_count schema_validation_remediation_count
      schema_validation_status_counts schema_validation_status_ids
      schema_validation_import_blocked failed_schema_validation_quality_gate_row_ids
      resource_availability_pressure_count resource_availability_reason_counts
      resource_availability_reason_ids unavailable_resource_reason_counts
      unavailable_resource_reason_ids station_availability_reason_counts
      station_availability_reason_ids resource_blocking_dimension_counts
      blocked_contact_ids_by_blocking_dimension blocked_contact_ids_by_spacecraft_id
      blocked_contact_ids_by_status
    ),
    operational_timeline: ~w(
      contract source_report_count source_report_row_count source_report_paths
      contact_feedback_count command_feedback_count maneuver_feedback_count
      observation_feedback_count station_throughput_feedback_count input_keys
      operational_kind_counts activity_id_counts activity_status_counts
      approval_status_counts required_operator_action_counts
      scheduler_handoff_status_counts timeline_integrity_issue_count
      dependency_integrity_issue_count exclusivity_integrity_issue_count
      timeline_integrity_issue_type_counts station_reservation_evidence_row_count
      station_reservation_expiration_evidence_row_count trust_boundary_status
      trust_boundaries branch_local_feedback_pressure
      branch_local_activity_routing_pressure branch_local_integrity_pressure
      branch_local_station_reservation_pressure feedback_source feedback_scope
      assumptions
    ),
    provider_counteroffer: ~w(
      provider_counteroffer_id provider_counteroffer_status
      provider_counteroffer_negotiation_state provider_counteroffer_reason_code
      provider_counteroffer_cost_delta provider_counteroffer_lock_deadline_s
      provider_counteroffer_lock_deadline_status provider_counteroffer_import_status
      import_readiness_status import_classification provider_counteroffer_starts_at_s
      provider_counteroffer_ends_at_s provider_counteroffer_start_delta_s
      provider_counteroffer_end_delta_s provider_counteroffer_duration_delta_s
      plan_impact_status affected_station_calendar_entry_ids affected_provider_entry_ids
      impact_counteroffer_ids ground_station_id starts_at_s ends_at_s
      station_calendar_entry_id station_calendar_provider_id
      station_calendar_provider_entry_id station_availability required_operator_action
      feedback_source feedback_scope feedback_key trust_boundary
      source_provider_counteroffer
    ),
    provider_reservation_request: ~w(
      contact_id source_activity_id source_activity_ids ground_station_id direction
      station_reservation_id station_reserved_by station_reservation_status
      station_reservation_expiration_status station_reservation_match_status
      provider_reservation_request_status provider_reservation_row_scope
      required_operator_action feedback_source feedback_scope trust_boundary assumptions
    ),
    quality_gate: ~w(
      report_id source_artifact_type source_artifact_id source_readiness_report_id
      readiness_level import_classification quality_gate_status gate_count
      passed_gate_count review_gate_count analysis_gate_count blocked_gate_count gate_id
      gate_status gate_classification gate_reason analysis_mode analysis_mode_source
      required_operator_action feedback_source feedback_scope feedback_key
      trust_boundary operator_training_requirement_count
      operator_training_requirement_counts required_operator_roles required_training_ids
      required_certification_ids required_qualification_ids import_readiness_row_count
      ready_for_import_count manifest_review_required_count blocked_import_count
      missing_import_count invalid_scheduler_handoff_count current_freshness_count
      stale_freshness_count unknown_freshness_count freshness_status_counts
      freshness_status_ids import_status_counts import_status_ids
      scheduler_handoff_status_counts scheduler_handoff_status_ids freshness_review_required
      import_preparation_required import_blocked
      stale_or_unknown_freshness_quality_gate_row_ids
      import_preparation_quality_gate_row_ids blocked_import_quality_gate_row_ids
      schema_validation_row_count schema_validation_pass_count
      schema_validation_fail_count schema_validation_error_count
      schema_validation_warning_count schema_validation_remediation_count
      schema_validation_status_counts schema_validation_status_ids
      schema_validation_import_blocked failed_schema_validation_quality_gate_row_ids
      resource_availability_pressure_count resource_availability_reason_counts
      resource_availability_reason_ids unavailable_resource_reason_counts
      unavailable_resource_reason_ids station_availability_reason_counts
      station_availability_reason_ids resource_blocking_dimension_counts
      blocked_contact_ids_by_blocking_dimension blocked_contact_ids_by_spacecraft_id
      blocked_contact_ids_by_status
    ),
    relay_data_path: ~w(
      ground_station_id route_id route_ids source_spacecraft_id source_spacecraft_ids
      relay_spacecraft_ids relay_chain_spacecraft_ids relay_hop_count
      ground_downlink_contact_id ground_downlink_contact_ids custody_status latency_s
      latency_limit_s latency_status risk_status risk_reasons product_ids collection_ids
      route_count relay_route_count direct_downlink_route_count custody_status_counts
      latency_status_counts risk_status_counts route_ids_by_custody_status
      route_ids_by_latency_status route_ids_by_risk_status
      route_ids_by_ground_station_id feedback_source feedback_scope feedback_key
      trust_boundary derivation_reasons assumptions
    ),
    resource_margin: ~w(
      type spacecraft_id scenario_id timeline_id source_activity_id
      replacement_activity_id source_activity_ids resource_margin_risk_type
      resource_field resource_margin_value resource_margin_threshold
      resource_margin_field_value suppressed_reason source_quality
      resource_trust_boundary_status operator_training_requirement_count
      required_operator_roles starts_at_s ends_at_s diff_status changed_fields
      required_operator_action requires_operator_review feedback_source feedback_scope
      feedback_key trust_boundary derivation_reasons
    ),
    station_reservation_conflict: ~w(
      contact_id source_activity_id source_activity_ids ground_station_id
      station_reservation_id station_reserved_by station_reservation_status
      station_reservation_expiration_status station_reservation_match_status
      station_reservation_expires_at_s derivation_reasons feedback_source feedback_scope
      trust_boundary
    ),
    station_reservation_hold_import_readiness: ~w(
      contact_id source_activity_id source_activity_ids ground_station_id direction
      station_reservation_id station_reserved_by station_reservation_status
      station_reservation_expiration_status station_reservation_match_status
      station_reservation_expires_at_s station_reservation_hold_import_status
      station_reservation_hold_import_readiness_summary_model
      station_reservation_hold_import_readiness_source
      station_reservation_hold_import_readiness_source_artifact_type
      station_reservation_hold_import_readiness_status
      station_reservation_hold_import_classification station_reservation_hold_count
      station_reservation_hold_ids station_reservation_hold_ids_by_import_status
      station_reservation_hold_ids_by_required_import_action
      station_reservation_hold_ids_by_direction
      station_reservation_hold_ids_by_direction_and_ground_station_id
      station_reservation_hold_contact_ids_by_import_status
      station_reservation_hold_contact_ids_by_expiration_status
      station_reservation_hold_contact_ids_by_direction
      station_reservation_hold_contact_ids_by_direction_and_ground_station_id
      station_reservation_hold_import_status_counts
      station_reservation_hold_required_import_action_counts
      station_reservation_hold_import_execution_boundary
      station_reservation_hold_provider_write station_reservation_hold_scheduler_write
      station_reservation_hold_reservation_acceptance
      source_station_reservation_hold_import_readiness_summary derivation_reasons
      feedback_source feedback_scope trust_boundary
    ),
    timeline_activity_lifecycle_state: ~w(
      activity_id timeline_id planned_activity_id realized_activity_id
      planned_timeline_id realized_timeline_id transition_decision
      status_transition_decision approval_transition_decision review_required
      requires_operator_review required_operator_action required_operator_actions
      operator_action_reasons import_action invalid_activity_input
      invalid_activity_input_count invalid_activity_input_reasons planned_status
      realized_status planned_status_category realized_status_category
      planned_approval_status realized_approval_status planned_approval_category
      realized_approval_category planned_locked realized_locked planned_executed
      realized_executed status_transition approval_transition
      planned_protection_decision realized_protection_decision feedback_source
      feedback_scope feedback_key trust_boundary derivation_reasons assumptions
    ),
    timeline_activity_precondition: ~w(
      activity_id timeline_id activity_type precondition_status
      blocked_precondition_count review_precondition_count blocked_precondition_types
      review_precondition_types dependency_activity_ids dependency_timeline_ids
      exclusive_with_activity_ids exclusive_with_timeline_ids
      duplicate_dependency_activity_ids duplicate_dependency_timeline_ids
      duplicate_exclusivity_activity_ids duplicate_exclusivity_timeline_ids
      allow_overlap invalid_activity_input invalid_activity_input_reason
      requires_operator_review required_operator_action feedback_source feedback_scope
      feedback_key trust_boundary derivation_reasons assumptions
    ),
    timeline_dependency_impact: ~w(
      activity_id timeline_id dependency_impact_scope dependency_impact_status
      operator_action_reason required_operator_action dependency_activity_ids
      dependency_timeline_ids exclusive_with_activity_ids exclusive_with_timeline_ids
      impacted_dependency_activity_ids impacted_dependency_timeline_ids
      impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
      feedback_source feedback_scope feedback_key trust_boundary derivation_reasons
    ),
    timeline_diff: ~w(
      contract source_report_count source_report_row_count source_report_paths
      duplicate_timeline_identity_count duplicate_source_timeline_identity_count
      duplicate_replacement_timeline_identity_count removed_downlink_count
      removed_observation_count changed_downlink_shortfall_count
      changed_contact_feedback_count changed_observation_count
      changed_observation_quality_feedback_count changed_command_feedback_count
      changed_maneuver_feedback_count diff_status_counts required_operator_action_counts
      duplicate_timeline_identity_scope_counts source_activity_id_counts
      replacement_activity_id_counts trust_boundary_status trust_boundaries
      branch_local_duplicate_identity_pressure branch_local_removed_activity_pressure
      branch_local_changed_activity_pressure branch_local_activity_routing_pressure
      branch_local_operator_review_pressure feedback_source feedback_scope assumptions
    ),
    timeline_feedback: ~w(
      contract source_report_count source_report_row_count source_report_paths
      input_keys status_counts feedback_kind_counts match_strategy_counts
      activity_id_counts scheduler_handoff_status_counts
      station_reservation_evidence_row_count
      station_reservation_expiration_evidence_row_count trust_boundary_status
      trust_boundaries branch_local_feedback_input_pressure
      branch_local_activity_routing_pressure branch_local_match_review_pressure
      branch_local_import_review_pressure branch_local_station_reservation_pressure
      feedback_source feedback_scope assumptions
    ),
    timeline_lifecycle_state: ~w(
      timeline_lifecycle_state_status planned_activity_count realized_activity_count
      row_count recordable_count preserved_count review_required_count
      duplicate_timeline_identity_count invalid_activity_input_count
      transition_decision_counts required_operator_action_counts
      operator_action_reason_counts import_action_counts planned_status_category_counts
      realized_status_category_counts status_transition_category_counts
      approval_transition_category_counts recordable_timeline_ids preserved_timeline_ids
      review_timeline_ids review_activity_ids invalid_activity_input_ids
      review_timeline_ids_by_required_operator_action
      review_timeline_ids_by_operator_action_reason
      review_timeline_ids_by_status_transition_category
      review_timeline_ids_by_approval_transition_category requires_operator_review
      required_operator_action feedback_source feedback_scope feedback_key
      trust_boundary derivation_reasons assumptions
    ),
    timeline_preservation: ~w(
      activity_id timeline_id timeline_preservation_status requires_preservation
      requires_operator_review status approval_status locked approved
      protection_decision protection_category protection_reason activity_count
      preserve_activity_count review_change_activity_count
      preservation_sensitive_activity_count preserve_activity_ids preserve_timeline_ids
      review_change_activity_ids review_change_timeline_ids
      preservation_sensitive_activity_ids preservation_sensitive_timeline_ids
      invalid_activity_input invalid_activity_input_reason required_operator_action
      feedback_source feedback_scope feedback_key trust_boundary derivation_reasons
      assumptions
    ),
    timeline_publication: ~w(
      publication_id publication_sequence publication_status
      downstream_invalidation_status dependency_impact_status source_artifact_id
      source_artifact_type publication_authority supersedes_artifact_ids
      downstream_product_ids invalidated_downstream_product_ids
      downstream_invalidation_reason_counts downstream_invalidation_reasons
      invalidated_downstream_product_ids_by_reason dependency_impact_row_count
      timeline_diff_row_count timeline_diff_changed_count
      timeline_diff_review_required_count changed_field_counts changed_fields
      changed_timeline_ids review_timeline_ids timeline_ids_by_changed_field
      feedback_source feedback_scope feedback_key trust_boundary derivation_reasons
      assumptions
    ),
    validation_refresh: ~w(
      report_id validation_status validation_mode validated_contract
      validated_artifact_family artifact_path issue_severity issue_path error_count
      warning_count remediation_count remediation_category remediation_action
      intended_use model_acceptance_status model_count accepted_count
      review_required_count blocked_count unknown_model_count status_counts
      validation_level_counts model_ids_by_status model_ids_by_validation_level
      model_ids_by_intended_use model_id model_status validation_level model_reason
      validation_safety_case_status evidence_status input_contract input_contracts
      evidence_ref evidence_count accepted_evidence_count review_required_evidence_count
      blocked_evidence_count model_blocked_count quality_gate_review_count
      quality_gate_blocked_count schema_error_count schema_warning_count
      evidence_status_counts evidence_refs_by_status evidence_refs_by_contract
      freshness_status state_quality_status accepted_snapshot_age_s
      horizon_start_offset_s max_snapshot_age_s max_horizon_start_offset_s stale_reasons
      unknown_reasons input_candidate_count kept_candidate_count dropped_candidate_count
      invalid_limit_count current_max_candidate_activities
      relaxed_max_candidate_activities candidate_limit_status refresh_budget_status
      required_operator_action feedback_source feedback_scope feedback_key
      trust_boundary
    )
  ]

  @doc "The field names of the pressure indicator `kind`."
  @spec fields(atom()) :: [String.t()]
  def fields(kind), do: Keyword.fetch!(@fields, kind)

  @doc "The kinds that have a field list, sorted."
  @spec kinds() :: [atom()]
  def kinds, do: Keyword.keys(@fields)
end
