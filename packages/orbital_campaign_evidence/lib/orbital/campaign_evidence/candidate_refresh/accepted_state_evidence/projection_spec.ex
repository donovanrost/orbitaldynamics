defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec do
  @moduledoc """
  Projection field lists, scan budgets and handoff constants for accepted-state evidence.
  """

  alias Orbital.OrbitData.EvidenceSpec

  @complete_quality_fields EvidenceSpec.complete_quality_fields()
  @covariance_fields EvidenceSpec.covariance_fields()

  @schema_contract "accepted_state_evidence_authority.v1"

  @warning_message "accepted-state OrbitData evidence requires operator review but has no CandidateRefresh decision authority"

  # Canonical feedback nested in a mission-state result artifact reaches depth
  # 12. Leave room for that supported composition while bounding traversal.
  @max_scan_depth 16

  # A refresh includes mission-state reports as well as spacecraft evidence.
  # Even the three-report capacity-pack fixture needs 738 nodes. Keep a finite
  # whole-wrapper budget large enough for ordinary composed planning inputs.
  @max_scan_nodes 8_192

  @max_abs_integer 9_007_199_254_740_991

  @max_abs_float 1.7976931348623157e308

  @max_spacecraft_states 128

  @max_issues 50

  @max_review_reasons 64

  @max_encoding_projection_paths 512

  @max_encoding_projection_actions 512

  @max_encoding_projection_segments 16

  @max_encoding_projection_segment_bytes 256

  @accepted_state_encoding_redaction %{
    "spacecraft_states" => [],
    "maneuver_execution_deltas" => []
  }

  @refresh_encoding_redaction %{
    "accepted_planning_state" => @accepted_state_encoding_redaction
  }

  @identity_keys ~w(content_identity source_identity covariance_source_identity)

  @auth_claim_keys ~w(
    authority
    authentication
    authenticated
    signature
    signed
    verified
    verified_authority
    trusted_authority
    source_authority
  )

  @direct_report_projection_fields ~w(
    scheduler_handoff_manifest
    candidate_diff_report
    candidate_rejection_report
    candidate_refresh_request_source_report_summary
    command_window_report
    constraint_report
    contact_allocation_capacity_pack_summary
    contact_allocation_provider_reservation_request_summary
    contact_allocation_report
    contact_allocation_reservation_conflict_summary
    contact_allocation_station_pressure_summary
    contact_allocation_summary
    contact_contention_report
    contact_contention_resolution_report
    contact_contention_resolution_summary
    contact_filter_report
    contact_intent
    contact_intent_summary
    contact_intents
    link_capacity_report
    link_capacity_summary
    maneuver_review_report
    model_acceptance_report
    objective_satisfaction_report
    objective_tradeoff_report
    operational_execution_boundary_summary
    operational_import_eligibility_summary
    operational_quality_gate_import_readiness_summary
    operational_quality_gate_operator_training_summary
    operational_quality_gate_schema_validation_summary
    operational_quality_gate_summary
    operational_quality_gate_unavailable_resource_summary
    operational_readiness_gate_summary
    operational_readiness_report
    operational_timeline_report
    operator_review_package
    provider_counteroffer_import_readiness_summary
    provider_counteroffer_plan_impact_summary
    provider_counteroffer_report
    provider_counteroffer_review_summary
    quality_gate_report
    realized_activities
    realized_activity
    realized_state
    realized_state_snapshot
    refresh_budget_report
    relay_data_path_summary
    resource_filter_report
    resource_filter_summary
    resource_projection_flow_summary
    resource_projection_report
    result_artifact
    schema_validation_batch_report
    schema_validation_report
    score_term_report
    source_scheduler_handoff_manifest
    source_candidate_diff_report
    source_candidate_rejection_report
    source_command_window_report
    source_constraint_report
    source_contact_allocation_capacity_pack_summary
    source_contact_allocation_provider_reservation_request_summary
    source_contact_allocation_report
    source_contact_allocation_reservation_conflict_summary
    source_contact_allocation_station_pressure_summary
    source_contact_allocation_summary
    source_contact_contention_report
    source_contact_contention_resolution_report
    source_contact_contention_resolution_summary
    source_contact_filter_report
    source_contact_intent
    source_contact_intent_summary
    source_contact_intents
    source_link_capacity_report
    source_link_capacity_summary
    source_maneuver_review_report
    source_model_acceptance_report
    source_objective_satisfaction_report
    source_objective_tradeoff_report
    source_operational_execution_boundary_summary
    source_operational_import_eligibility_summary
    source_operational_quality_gate_import_readiness_summary
    source_operational_quality_gate_operator_training_summary
    source_operational_quality_gate_schema_validation_summary
    source_operational_quality_gate_summary
    source_operational_quality_gate_unavailable_resource_summary
    source_operational_readiness_gate_summary
    source_operational_readiness_report
    source_operational_timeline_report
    source_operator_review_package
    source_provider_counteroffer_import_readiness_summary
    source_provider_counteroffer_plan_impact_summary
    source_provider_counteroffer_report
    source_provider_counteroffer_review_summary
    source_quality_gate_report
    source_realized_activities
    source_realized_activity
    source_realized_state
    source_realized_state_snapshot
    source_refresh_budget_report
    source_relay_data_path_summary
    source_resource_filter_report
    source_resource_filter_summary
    source_resource_projection_flow_summary
    source_resource_projection_report
    source_result_artifact
    source_schema_validation_batch_report
    source_schema_validation_report
    source_score_term_report
    source_station_calendar_precedence_summary
    source_station_calendar_report
    source_station_reservation_hold_import_readiness_summary
    source_station_reservation_hold_summary
    source_station_reservation_report
    source_station_reservation_review_summary
    source_timeline_activity_approval_state
    source_timeline_activity_lifecycle_state
    source_timeline_activity_precondition_summary
    source_timeline_activity_state
    source_timeline_activity_status_state
    source_timeline_dependency_impact_summary
    source_timeline_diff_report
    source_timeline_diff_summary
    source_timeline_feedback_report
    source_timeline_integrity_report
    source_timeline_lifecycle_state_summary
    source_timeline_publication_summary
    source_timeline_transition_application_report
    source_timeline_transition_application_summary
    source_validation_safety_case_summary
    station_calendar_precedence_summary
    station_calendar_report
    station_reservation_hold_import_readiness_summary
    station_reservation_hold_summary
    station_reservation_report
    station_reservation_review_summary
    timeline_activity_approval_state
    timeline_activity_lifecycle_state
    timeline_activity_precondition_summary
    timeline_activity_state
    timeline_activity_status_state
    timeline_dependency_impact_summary
    timeline_diff_report
    timeline_diff_summary
    timeline_feedback_report
    timeline_integrity_report
    timeline_lifecycle_state_summary
    timeline_publication_summary
    timeline_transition_application_report
    timeline_transition_application_summary
    validation_safety_case_summary
  )

  @source_report_collection_projection_fields ~w(
	    source_candidate_diff_reports
	    source_candidate_rejection_reports
	    source_command_window_reports
	    source_constraint_reports
	    source_contact_allocation_reports
	    source_contact_contention_reports
	    source_contact_contention_resolution_reports
	    source_contact_filter_reports
	    source_contact_intents
	    source_freshness_reports
	    source_link_capacity_reports
	    source_maneuver_review_reports
	    source_model_acceptance_reports
	    source_objective_satisfaction_reports
	    source_objective_tradeoff_reports
	    source_operational_readiness_reports
	    source_operational_timeline_reports
	    source_provider_counteroffer_reports
	    source_quality_gate_reports
	    source_refresh_budget_reports
	    source_resource_filter_reports
	    source_resource_projection_reports
	    source_schema_validation_reports
	    source_score_term_reports
	    source_station_calendar_reports
	    source_station_reservation_reports
	    source_timeline_activity_lifecycle_states
	    source_timeline_activity_precondition_summaries
	    source_timeline_activity_states
	    source_timeline_dependency_impact_summaries
	    source_timeline_diff_reports
	    source_timeline_feedback_reports
	    source_timeline_integrity_reports
	    source_timeline_lifecycle_state_summaries
	    source_timeline_publication_summaries
	    source_timeline_transition_application_reports
	    source_validation_safety_case_summaries
	  )

  @accepted_state_core_projection_fields ~w(
    accepted_at
    current_epoch
    current_epoch_s
    ground_network
    maneuver_execution_deltas
    objectives
    operational_feedback
    provenance
    quality
    remaining_horizon
    resource_summaries
    schema_contract
    snapshot_id
    source
    spacecraft_states
    station_calendar
    station_calendar_provider
    targets
  )

  @refresh_core_projection_fields ~w(
	    accepted_planning_state
	    approval_policy
    candidate_limit_policy
    campaign_environment
    constraints
    contact_allocation_policy
    current_epoch
    current_epoch_s
    freshness_policy
    ground_network
    mission_state
    model_assumptions
    objectives
    operational_feedback
    prior_candidate_activities
    remaining_horizon
    resource_filter_policy
    resource_summaries
    run_input_sources
    schema_contract
    scoring_policy
    source_reports
    station_calendar
    station_calendar_provider
	    targets
	  )

  @candidate_refresh_nested_consumer_fields ~w(
      antenna_available
      antenna_available?
      degraded
      degraded?
      incompatible_activity_types
      payload_available
      payload_available?
      power_margin
      source_quality
      suppressed_activity_types
	    _source_report_trust_boundary
	    access
	    access_windows
	    activity_context
	    activity_id
	    activity_type
	    actual_downlink_mb
	    actual_latency_s
	    allocation_reason
	    allow_overlap
	    allowed_state_quality_levels
	    altitude_km
	    approval_policy
	    assumptions
	    availability
	    availability_overrides
	    available
	    available_capacity_fraction
	    avoid_eclipse
	    blocked_candidate_id
	    blocked_contact_ids_by_spacecraft_id
	    blur_score
	    body
	    candidate_activities
	    candidate_activity_id
	    candidate_limit_policy
	    capacity_bps
	    capacity_fraction
	    capacity_model
	    capacity_pack_capacity_fraction
	    center_name
	    cloud_cover_fraction
	    collection_ids
	    contact
	    contact_allocation
	    contact_allocation_policy
	    contact_candidate
	    contact_candidates
	    contact_id
	    contact_ids
	    contact_success_rate
	    contact_type
	    contacts
	    contract
	    count
	    coverage
	    data_path_id
	    default
	    dependency_timeline_ids
	    direction
	    directions
	    downlink_activity_id
	    downlink_demand_mb
	    downlink_mb
	    downlink_rate_mb_s
	    drag_area_m2
	    drag_coefficient
	    dropped_candidate_count
	    dry_mass_kg
	    duration_s
	    eclipse
	    eclipse_intervals
	    eclipse_overlap_s
	    effective_allocation_status
	    end_s
	    ends_at_s
	    environment
	    epoch_s
	    evidence
	    executable_beam_digests
	    expires_at
	    expires_at_s
	    filters
	    frame
	    freshness_policy
	    fuel_margin
	    generated_at
	    ground_network
	    ground_station
	    ground_station_id
	    hold_expires_at_s
	    id
	    image_quality_score
	    image_quality_status
	    initial_state
	    invalid_candidate_limit_policy
	    invalid_candidate_limit_policy_reason
	    invalid_resource_summary_input_count
	    j2
	    latency_limit_s
	    latency_s
	    latitude_deg
	    lifecycle_state
	    longitude_deg
	    maneuver_execution_deltas
	    maneuvers
	    max_candidate_activities
	    max_candidates
	    max_horizon_start_offset_s
	    max_snapshot_age_s
	    metadata
	    min_activity_duration_s
	    minimum_elevation_deg
	    mission_state
	    mode
	    model_assumptions
	    mu_km3_s2
	    network_access
	    objective_id
	    objectives
	    observation_success_rate
	    operational_readiness
	    overlap_ends_at_s
	    overlap_starts_at_s
	    output_step_s
	    path
	    paths
	    planned_ground_station_id
	    planned_target_id
	    position_km
	    precondition_status
	    priority
	    product_ids
	    propagation
	    propellant_mass_kg
	    provenance
	    provider_entry_id
	    provider_id
	    publication_id
	    quality
	    quality_gate
	    reason
	    refresh_id
	    relay_chain_spacecraft_ids
	    relay_path
	    remaining_horizon
	    report_id
	    required_downlink_mb
	    required_observations
	    reservation_expires_at_s
	    reservation_hold_expires_at_s
	    reservation_id
	    reservation_match_status
	    reservation_status
	    reserved_by
	    resource_availability_overrides
	    resource_blocked_contact_ids_by_spacecraft_id
	    resource_blocking_dimension
	    resource_filter_policy
	    resource_id
	    resource_margin_overrides
	    resource_name
	    resource_pressure_rows
	    resource_provenance
	    resource_scope
	    resource_summaries
	    resource_trust_boundary
	    review_required
	    root_max_iterations
	    root_tolerance_s
	    route_id
	    row_count
	    run_input_sources
	    satellite
	    satellite_id
	    scenario_id
	    scenario_snapshot_id
	    score
	    scoring_policy
	    selection_scope
	    selected_contact_id
	    source
	    source_activity_context
	    source_activity_id
	    source_artifact_id
	    source_artifact_type
	    source_candidate_limit_policy
	    source_contact
	    source_contact_allocation
	    source_contact_candidate
	    source_contact_candidates
	    source_contacts
	    source_contention_recommendation
	    source_family
	    source_quality_gate_report_id
	    source_readiness_report_id
	    source_reports
	    source_resource_suppression
	    source_revision
	    source_station_calendar_entry
	    source_station_calendar_overlaps
	    source_station_calendar_provider_contention
	    source_summary_model
	    source_summary_schema_contract
	    source_summary_validation_status
	    source_window
	    source_window_id
	    spacecraft
	    spacecraft_availability
	    spacecraft_available
	    spacecraft_id
	    spacecraft_states
	    start_s
	    starts_at_s
	    state
	    state_vector
	    station_availability
	    station_calendar
	    station_calendar_ambiguous_entry_count
	    station_calendar_ambiguous_entry_ids
	    station_calendar_directions
	    station_calendar_entry_ambiguous
	    station_calendar_entry_id
	    station_calendar_overlap_availabilities
	    station_calendar_overlap_count
	    station_calendar_overlap_entry_ids
	    station_calendar_precedence_availability
	    station_calendar_provider
	    station_calendar_provider_entry_id
	    station_calendar_provider_id
	    station_calendar_reservation_expires_at_s
	    station_calendar_reservation_ids
	    station_calendar_reservation_overlap_count
	    station_calendar_reservation_statuses
	    station_calendar_reserved_by
	    station_calendar_status
	    station_calendar_trust_boundary
	    station_calendar_trust_boundary_status
	    station_capacity_fraction
	    station_contention_status
	    station_id
	    station_reservation_expires_at_s
	    station_reservation_id
	    station_reservation_match_status
	    station_reservation_status
	    station_reserved_by
	    status
	    storage_capacity_mb
	    storage_used_mb
	    study_id
	    summary
	    supersedes_artifact_ids
	    suppressed_candidate_count
	    suppressed_reason
	    target
	    target_id
	    targets
	    threshold
	    timeline_id
	    timeline_identity
	    time_scale
	    trust_boundaries
	    trust_boundary
	    trust_boundary_status
	    type
	    velocity_km_s
	    window_id
	    window_type
	  )

  @accepted_state_projection_fields Enum.sort(
                                      Enum.uniq(
                                        @accepted_state_core_projection_fields ++
                                          @direct_report_projection_fields ++
                                          @source_report_collection_projection_fields
                                      )
                                    )

  @refresh_projection_fields Enum.sort(
                               Enum.uniq(
                                 @refresh_core_projection_fields ++
                                   @direct_report_projection_fields ++
                                   @source_report_collection_projection_fields
                               )
                             )

  @evidence_authority_contract_fields ~w(
    accepted_state_encoding_projection_paths
    accepted_state_encoding_projection_required
    action
    artifact_type
    authenticated
    authentication
    authority
    build_encoding_projection_actions
    carry_through_surfaces
    claim
    component_order
    content_identity
    content_identity_authority
    conversion_applied
    covariance_authority
    covariance_component_order
    covariance_epoch
    covariance_epoch_binding
    covariance_frame_binding
    covariance_matrix_6x6
    covariance_numerical_check
    covariance_propagation_status
    covariance_ref_frame
    covariance_reference_frame
    covariance_source_identity
    covariance_status
    covariance_unit_contract
    created_by
    decision_authority
    declaration
    detail
    epoch
    evidence_authority
    frame
    generated_at
    handoff_status
    input_format
    issue_count
    issues
    known_limits
    l6_exclusions
    level
    matched
    metadata
    mixed_unit_declarations
    name
    omitted_issue_count
    position_km
    position_position
    position_velocity
    provenance
    quality
    reason
    review_reasons
    review_required
    scenario_id
    schema_contract
    schema_version
    scope
    seconds
    femtoseconds
    segments
    sha256
    signature
    signed
    source
    source_authority
    source_identity
    source_ref_frame
    source_revision
    spacecraft_id
    spacecraft_state_count
    state_evidence_scope
    state_epoch
    state_vector
    states_missing_covariance_evidence_count
    states_with_covariance_evidence_count
    status
    system
    time_scale
    trusted_authority
    velocity_km_s
    velocity_velocity
    verified
    verified_authority
  )

  @encoding_projection_fields Enum.sort(
                                Enum.uniq(
                                  @accepted_state_projection_fields ++
                                    @refresh_projection_fields ++
                                    @candidate_refresh_nested_consumer_fields ++
                                    @covariance_fields ++
                                    @complete_quality_fields ++
                                    @identity_keys ++
                                    @auth_claim_keys ++
                                    @evidence_authority_contract_fields
                                )
                              )

  @encoding_projection_field_set MapSet.new(@encoding_projection_fields)

  @negative_authority_values ~w(
    false
    no
    none
    not_applicable
    not_authenticated
    unauthenticated
    not_authority
    no_authority
    not_provided
    not_provided_by_byte_identity
    byte_identity_not_authority
    byte_identity_only
  )

  @build_encoding_unsafe_reasons ~w(
    accepted_state_evidence_binary_oversize
    accepted_state_evidence_improper_list_shape
    accepted_state_evidence_integer_oversize
    accepted_state_evidence_invalid_utf8
    accepted_state_evidence_node_budget_exceeded
    accepted_state_evidence_shape_deep
    accepted_state_evidence_shape_oversize
    accepted_state_maneuver_execution_deltas_oversize
    accepted_state_spacecraft_states_oversize
    atom_string_alias_collision
    invalid_accepted_state_shape
    invalid_maneuver_execution_deltas_shape
    invalid_spacecraft_states_shape
    unsupported_accepted_state_evidence_atom
    unsupported_accepted_state_evidence_atom_key
    unsupported_accepted_state_evidence_key
    unsupported_accepted_state_evidence_value
  )

  @handoff_surfaces [
    "accepted_planning_state.evidence_authority",
    "provenance.accepted_planning_state.evidence_authority"
  ]

  def moduledoc, do: @moduledoc
  def schema_contract, do: @schema_contract
  def warning_message, do: @warning_message
  def max_scan_depth, do: @max_scan_depth
  def max_scan_nodes, do: @max_scan_nodes
  def max_abs_integer, do: @max_abs_integer
  def max_abs_float, do: @max_abs_float
  def max_spacecraft_states, do: @max_spacecraft_states
  def max_issues, do: @max_issues
  def max_review_reasons, do: @max_review_reasons
  def max_encoding_projection_paths, do: @max_encoding_projection_paths
  def max_encoding_projection_actions, do: @max_encoding_projection_actions
  def max_encoding_projection_segments, do: @max_encoding_projection_segments
  def max_encoding_projection_segment_bytes, do: @max_encoding_projection_segment_bytes
  def accepted_state_encoding_redaction, do: @accepted_state_encoding_redaction
  def refresh_encoding_redaction, do: @refresh_encoding_redaction
  def identity_keys, do: @identity_keys
  def auth_claim_keys, do: @auth_claim_keys
  def direct_report_projection_fields, do: @direct_report_projection_fields
  def source_report_collection_projection_fields, do: @source_report_collection_projection_fields
  def accepted_state_core_projection_fields, do: @accepted_state_core_projection_fields
  def refresh_core_projection_fields, do: @refresh_core_projection_fields
  def candidate_refresh_nested_consumer_fields, do: @candidate_refresh_nested_consumer_fields
  def accepted_state_projection_fields, do: @accepted_state_projection_fields
  def refresh_projection_fields, do: @refresh_projection_fields
  def evidence_authority_contract_fields, do: @evidence_authority_contract_fields
  def encoding_projection_fields, do: @encoding_projection_fields
  def encoding_projection_field_set, do: @encoding_projection_field_set
  def negative_authority_values, do: @negative_authority_values
  def build_encoding_unsafe_reasons, do: @build_encoding_unsafe_reasons
  def handoff_surfaces, do: @handoff_surfaces
end
