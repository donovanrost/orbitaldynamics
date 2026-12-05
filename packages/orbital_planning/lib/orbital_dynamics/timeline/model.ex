defmodule OrbitalDynamics.Timeline.Model do
  @moduledoc """
  Declared vocabulary, model limits and capabilities of the timeline reports.
  """

  alias OrbitalDynamics.Timeline.RevisionReplay

  @schema_contract "operational_timeline_report.v1"
  @diff_schema_contract "timeline_diff_report.v1"
  @diff_summary_schema_contract "timeline_diff_summary.v1"
  @integrity_report_schema_contract "timeline_integrity_report.v1"
  @dependency_impact_summary_schema_contract "timeline_dependency_impact_summary.v1"
  @publication_summary_schema_contract "timeline_publication_summary.v1"
  @activity_state_schema_contract "timeline_activity_state.v1"
  @activity_precondition_summary_schema_contract "timeline_activity_precondition_summary.v1"
  @activity_status_state_schema_contract "timeline_activity_status_state.v1"
  @activity_approval_state_schema_contract "timeline_activity_approval_state.v1"
  @activity_lifecycle_state_schema_contract "timeline_activity_lifecycle_state.v1"
  @preservation_report_schema_contract "timeline_preservation_report.v1"
  @preservation_status_schema_contract "timeline_preservation_status.v1"
  @lifecycle_state_summary_schema_contract "timeline_lifecycle_state_summary.v1"
  @transition_application_schema_contract "timeline_transition_application_report.v1"
  @transition_application_summary_schema_contract "timeline_transition_application_summary.v1"
  @candidate_rejection_schema_contract "candidate_rejection_report.v1"
  @executed_statuses OrbitalDynamics.Activity.Lifecycle.executed_statuses(:string)
  @approval_statuses OrbitalDynamics.Activity.Lifecycle.approval_statuses(:string)
  @activity_statuses OrbitalDynamics.Activity.Lifecycle.activity_statuses(:string)
  @required_operator_actions ~w(
    monitor_activity
    none_locked_activity
    none_terminal_activity
    prepare_cadence_import
    resolve_blocked_activity
    resolve_contact_conflict
    resolve_rejected_activity
    review_activity_approval
    review_command_contact
    review_duplicate_timeline_identity
    review_invalid_activity_input
    review_invalid_cadence_import
    review_terminal_activity_exception
    review_timeline_integrity
  )
  @timeline_diff_required_operator_actions ~w(
    none
    record_timeline_change
    review_added_activity
    review_changed_executed_activity
    review_changed_protected_activity
    review_duplicate_timeline_identity
    review_invalid_activity_input
    review_removed_activity
    review_removed_executed_activity
    review_removed_protected_activity
    review_timeline_change
    review_timeline_integrity
  )
  @transition_decision_required_operator_actions Enum.sort(
                                                   @timeline_diff_required_operator_actions ++
                                                     ["review_activity_transition"]
                                                 )
  @timeline_diff_statuses ~w(added removed changed unchanged)
  @transition_decisions ~w(none preserve_source record review)
  @transition_application_statuses ~w(
    no_activity
    operator_review_required
    replacement_recorded
    replacement_unchanged
    selected_timeline_integrity_review_required
    source_preserved_pending_review
    source_unchanged
  )
  @lifecycle_transition_types ~w(added changed removed)
  @status_transition_categories ~w(
    executed_activity_changed
    executed_activity_removed
    execution_recorded
    repair_status_recorded
    status_added
    status_block_cleared
    status_blocked
    status_changed
    status_removed
    terminal_exception_recorded
    terminal_exception_reopened
    unsupported_status
  )
  @approval_transition_categories ~w(
    approval_added
    approval_blocked
    approval_changed
    approval_granted
    approval_regressed
    approval_rejected
    approval_removed
    approval_review_required
    protected_approval_removed
    unsupported_approval_status
  )
  @execution_boundaries ~w(planned_not_commanded)
  @timeline_integrity_issue_types ~w(
    dependency_cycle
    dependency_order_violation
    duplicate_dependency_activity
    duplicate_dependency_timeline
    duplicate_exclusivity_activity
    duplicate_exclusivity_timeline
    exclusivity_group_overlap
    exclusivity_overlap
    invalid_activity_input
    missing_dependency_activity
    missing_dependency_timeline
    self_dependency_activity
    self_dependency_timeline
  )
  @dependency_impact_summary_fields ~w(
    changed_source_activity_count
    changed_source_timeline_count
    dependency_impact_status
    dependent_activity_count
    source_dependent_activity_count
    replacement_dependent_activity_count
    impacted_source_activity_ids
    impacted_source_timeline_ids
    dependent_activity_ids
    dependent_timeline_ids
    source_dependent_activity_ids
    source_dependent_timeline_ids
    replacement_dependent_activity_ids
    replacement_dependent_timeline_ids
    impacted_dependency_activity_ids
    impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids
    impacted_exclusive_with_timeline_ids
    dependency_impact_rows
  )
  @publication_summary_fields ~w(
    publication_id
    publication_sequence
    publication_status
    downstream_invalidation_status
    publication_authority
    source_artifact_id
    source_artifact_type
    supersedes_artifact_ids
    downstream_product_ids
    invalidated_downstream_product_ids
    downstream_invalidation_reason_counts
    invalidated_downstream_product_ids_by_reason
    dependency_impact_status
    dependency_impact_row_count
    source_timeline_dependency_impact_summary
    impacted_source_activity_ids
    impacted_source_timeline_ids
    dependent_activity_ids
    dependent_timeline_ids
    source_dependent_activity_ids
    source_dependent_timeline_ids
    replacement_dependent_activity_ids
    replacement_dependent_timeline_ids
    impacted_dependency_activity_ids
    impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids
    impacted_exclusive_with_timeline_ids
    source_timeline_diff_summary
    timeline_diff_row_count
    timeline_diff_changed_count
    timeline_diff_review_required_count
    changed_field_counts
    changed_timeline_ids
    review_timeline_ids
    timeline_ids_by_changed_field
  )
  @dependency_impact_statuses ~w(clear review_required)
  @publication_dependency_impact_statuses ~w(clear not_evaluated review_required)
  @publication_downstream_invalidation_statuses ~w(clear invalidated)
  @publication_downstream_invalidation_reasons ~w(
    dependency_impact_review_required
    explicit_downstream_invalidation
    superseded_publication
  )
  @publication_statuses ~w(published published_with_downstream_invalidations review_required)
  @candidate_rejection_reasons ~w(
    no_access_window
    no_target_visibility_window
    eclipse_conflict
    battery_margin_too_low
    storage_full
    fuel_margin_too_low
    payload_unavailable
    antenna_unavailable
    station_unavailable
    station_reserved
    station_capacity_reduced
    contact_too_short
    target_already_satisfied
    better_spacecraft_assigned
    overlaps_locked_timeline_item
    command_authority_missing
    policy_blocked
    stale_state
    model_incompatible
    quality_gate_failed
    invalid_candidate_input
    declared_rejection
  )
  @candidate_rejection_station_capacity_fraction_fields OrbitalDynamics.Timeline.CandidateRejectionStationPolicy.capacity_fraction_fields()
  @candidate_rejection_station_capacity_fraction_paths Enum.flat_map(
                                                         @candidate_rejection_station_capacity_fraction_fields,
                                                         fn field ->
                                                           [
                                                             [field],
                                                             ["metadata", field],
                                                             [
                                                               "source_station_calendar_entry",
                                                               field
                                                             ],
                                                             [
                                                               "source_station_calendar_overlaps",
                                                               field
                                                             ]
                                                           ]
                                                         end
                                                       )
  @candidate_rejection_station_capacity_value_paths for path <-
                                                          @candidate_rejection_station_capacity_fraction_paths,
                                                        do: {:fraction, path}
  @candidate_rejection_actions ~w(none review_candidate_rejection)
  @command_contact_directions OrbitalDynamics.Timeline.OperationalRowClassificationPolicy.command_contact_directions()
  @operational_kinds ~w(activity attitude coast command contact health_check maneuver observation)
  @activity_lighting_field_aliases [
    {"lighting_condition", ["lighting_condition", "lighting_status"]},
    {"lighting_condition_detail", ["lighting_condition_detail", "lighting_detail"]},
    {"lighting_condition_model", ["lighting_condition_model", "lighting_model"]},
    {"lighting_detail_model", ["lighting_detail_model", "lighting_detail_source"]},
    {"lighting_confidence", ["lighting_confidence", "lighting_confidence_label"]}
  ]
  @diff_activity_context_compare_fields ~w(
    contact_result
    command_result
    command_success
    command_window_id
    command_window_type
    maneuver_id
    command_success_factor
    command_success_factor_source
    contact_success
    contact_success_factor
    contact_success_factor_source
    pointing_mode
    pointing_target_id
    boresight_axis
    off_nadir_angle_deg
    slew_angle_deg
    slew_rate_deg_s
    pointing_error_deg
    pointing_status
    pointing_model
    pointing_source
    pointing_confidence
    attitude_mode
    attitude_target_id
    roll_deg
    pitch_deg
    yaw_deg
    attitude_error_deg
    attitude_status
    attitude_model
    attitude_source
    attitude_confidence
    link_protocol
    frequency_band
    modulation
    coding_scheme
    polarization
    data_rate_mbps
    downlink_rate_mbps
    data_rate_mb_s
    downlink_rate_mb_s
    actual_data_rate_mbps
    actual_downlink_rate_mbps
    actual_data_rate_mb_s
    actual_downlink_rate_mb_s
    actual_data_rate_throughput_derivation
    delivered_rate_mbps
    received_rate_mbps
    delivered_rate_mb_s
    received_rate_mb_s
    actual_duration_s
    actual_contact_duration_s
    contact_duration_s
    link_margin_db
    snr_db
    eb_no_db
    bit_error_rate
    packet_loss_rate
    frame_loss_rate
    carrier_lock
    symbol_lock
    link_quality_status
    thermal_zone_id
    temperature_c
    planned_temperature_c
    actual_temperature_c
    temperature_delta_c
    min_operating_temperature_c
    max_operating_temperature_c
    thermal_margin_c
    thermal_status
    thermal_model
    thermal_source
    thermal_confidence
    resource_id
    eclipse_overlap_fraction
    eclipse_overlap_s
    image_quality_score
    image_quality_status
    image_quality_source
    cloud_cover_fraction
    blur_score
    lighting_condition
    lighting_condition_detail
    lighting_condition_model
    lighting_detail_model
    lighting_confidence
    source_window
    resource_source_quality
    resource_trust_boundary
    resource_trust_boundary_status
    fuel_margin
    power_margin
    storage_margin
    downlink_margin
    battery_capacity_wh
    battery_energy_used_wh
    battery_energy_generated_wh
    battery_state_of_charge
    spacecraft_available
    payload_available
    antenna_available
    degraded
    planned_data_volume_mb
    planned_volume_mb
    actual_data_volume_mb
    actual_volume_mb
    data_volume_completion_fraction
    data_volume_delta_mb
    collection_ends_at_s
    planned_delivery_at_s
    actual_delivery_at_s
    max_latency_s
    planned_latency_s
    actual_latency_s
    latency_delta_s
    latency_margin_s
    execution_uncertainty
    maneuver_success_factor
    maneuver_success_factor_source
    observation_objective_count
    observation_objective_ids
    observation_objective_source
    observation_objective_types
    observation_success_factor
    observation_success_factor_source
    planned_estimated_throughput_mb
    actual_throughput_mb
    throughput_completion_fraction
    throughput_delta_mb
    required_downlink_mb
    required_volume_mb
    required_data_volume_mb
    target_downlink_mb
    target_volume_mb
    target_data_volume_mb
    min_downlink_mb
    candidate_downlink_mb
    selected_downlink_mb
    selected_data_volume_mb
    selected_volume_mb
    delivered_data_volume_mb
    received_data_volume_mb
    downlink_completion_ratio
    selected_downlink_shortfall_mb
    selected_data_volume_shortfall_mb
    data_volume_shortfall_mb
    actual_data_volume_shortfall_mb
    missing_data_volume_mb
    required_data_volume_gap_mb
    downlink_requirement_status
    downlink_completion_source
    downlink_completion_sources
    station_calendar_trust_boundary_status
    station_calendar_provider_id
    station_calendar_provider_entry_id
    setup_duration_s
    cooldown_duration_s
    telemetry_confirmation_required
    telemetry_confirmation_status
    trust_boundary
    provenance
    source_station_calendar_entry
    source_station_calendar_overlaps
    station_calendar_directions
  )
  @diff_compare_fields [
                         "activity_id",
                         "activity_type",
                         "status",
                         "approval_status",
                         "locked",
                         "allow_overlap",
                         "starts_at_s",
                         "ends_at_s",
                         "direction",
                         "spacecraft_id",
                         "ground_station_id",
                         "target_id",
                         "source_window_id",
                         "source_window_type",
                         "station_availability",
                         "station_calendar_entry_id",
                         "station_calendar_provider_id",
                         "station_calendar_provider_entry_id",
                         "station_calendar_status",
                         "station_calendar_overlap_count",
                         "station_calendar_overlap_entry_ids",
                         "station_calendar_overlap_availabilities",
                         "station_calendar_entry_ambiguous",
                         "station_calendar_ambiguous_entry_count",
                         "station_calendar_ambiguous_entry_ids",
                         "station_contention_status",
                         "station_reservation_id",
                         "station_reservation_expires_at_s",
                         "station_reserved_by",
                         "station_reservation_status",
                         "station_reservation_match_status",
                         "station_calendar_reservation_overlap_count",
                         "station_calendar_reservation_expires_at_s",
                         "station_calendar_reservation_ids",
                         "station_calendar_reserved_by",
                         "station_calendar_reservation_statuses",
                         "schedule_conflict_status",
                         "dependency_activity_ids",
                         "dependency_timeline_ids",
                         "exclusive_with_activity_ids",
                         "exclusive_with_timeline_ids"
                       ] ++ @diff_activity_context_compare_fields

  @doc """
  Declares the operational timeline report model and known limits.
  """
  def capabilities do
    %{
      artifact_contract: @schema_contract,
      diff_artifact_contract: @diff_schema_contract,
      diff_summary_artifact_contract: @diff_summary_schema_contract,
      integrity_report_artifact_contract: @integrity_report_schema_contract,
      dependency_impact_summary_artifact_contract: @dependency_impact_summary_schema_contract,
      publication_summary_artifact_contract: @publication_summary_schema_contract,
      activity_state_artifact_contract: @activity_state_schema_contract,
      activity_precondition_summary_artifact_contract:
        @activity_precondition_summary_schema_contract,
      activity_status_state_artifact_contract: @activity_status_state_schema_contract,
      activity_approval_state_artifact_contract: @activity_approval_state_schema_contract,
      activity_lifecycle_state_artifact_contract: @activity_lifecycle_state_schema_contract,
      preservation_report_artifact_contract: @preservation_report_schema_contract,
      preservation_status_artifact_contract: @preservation_status_schema_contract,
      lifecycle_state_summary_artifact_contract: @lifecycle_state_summary_schema_contract,
      transition_application_artifact_contract: @transition_application_schema_contract,
      transition_application_summary_artifact_contract:
        @transition_application_summary_schema_contract,
      timeline_revision_contract: RevisionReplay.schema_contract(),
      timeline_revision_identity_scheme: RevisionReplay.identity_scheme(),
      timeline_revision_canonicalization: RevisionReplay.canonicalization(),
      timeline_revision_replay_limits: [
        :pure_artifact_replay,
        :no_revision_store,
        :no_locking,
        :no_external_workflow,
        :no_planner_default_change,
        :no_schedule_mutation,
        :no_distributed_concurrency_guarantee
      ],
      candidate_rejection_artifact_contract: @candidate_rejection_schema_contract,
      model: :selected_activity_operational_context_summary,
      validation_level: :artifact_contract,
      supported_activity_types: [
        "observe",
        "downlink",
        "planned_contact",
        "contact",
        "command",
        "tracking",
        "health_check",
        "slew",
        "attitude",
        "coast",
        "impulsive_burn"
      ],
      operational_kinds: @operational_kinds,
      activity_statuses: @activity_statuses,
      approval_statuses: @approval_statuses,
      provider_direction_aliases: provider_direction_aliases(),
      activity_status_aliases: activity_status_aliases(),
      approval_status_aliases: approval_status_aliases(),
      provider_result_map_value_keys:
        OrbitalDynamics.Activity.Normalize.provider_result_map_value_keys(),
      activity_lighting_field_aliases: field_alias_metadata(@activity_lighting_field_aliases),
      unit_interval_activity_field_aliases:
        field_alias_metadata(OrbitalDynamics.Activity.Normalize.unit_interval_field_aliases()),
      required_operator_actions: @required_operator_actions,
      timeline_diff_required_operator_actions: @timeline_diff_required_operator_actions,
      timeline_diff_statuses: @timeline_diff_statuses,
      timeline_diff_compare_fields: @diff_compare_fields,
      timeline_diff_activity_context_compare_fields: @diff_activity_context_compare_fields,
      transition_decision_required_operator_actions:
        @transition_decision_required_operator_actions,
      transition_decisions: @transition_decisions,
      transition_application_statuses: @transition_application_statuses,
      lifecycle_transition_types: @lifecycle_transition_types,
      status_transition_categories: @status_transition_categories,
      approval_transition_categories: @approval_transition_categories,
      activity_precondition_statuses:
        OrbitalDynamics.Activity.capabilities().precondition_statuses,
      activity_precondition_types: OrbitalDynamics.Activity.capabilities().precondition_types,
      activity_precondition_row_semantics:
        OrbitalDynamics.Activity.capabilities().precondition_row_semantics,
      diff_helpers: [
        :diff_report,
        :diff_summary
      ],
      timeline_integrity_helpers: [
        :integrity_report,
        :dependency_impact_summary,
        :publication_summary
      ],
      lifecycle_preservation_helpers: [
        :preservation_status,
        :preservation_report
      ],
      normalization_helpers: [
        :normalize_activity,
        :normalize_activities,
        :timeline_identity,
        :activity_precondition_summary,
        :activity_context
      ],
      candidate_rejection_helpers: [
        :candidate_rejection_report
      ],
      transition_helpers: [
        :activity_transition,
        :activity_lifecycle_state,
        :lifecycle_state_summary,
        :activity_status_state,
        :activity_approval_state,
        :status_transition,
        :approval_transition,
        :transition_activity_status,
        :transition_activity_approval_status,
        :apply_lifecycle_event,
        :protection_decision,
        :transition_decision,
        :transition_application,
        :transition_application_summary,
        :transition_application_report,
        :replay_transition_application_report,
        :transition_selected_activities
      ],
      public_facades: [
        :operational_timeline_report,
        :normalize_timeline_activity,
        :normalize_timeline_activities,
        :timeline_diff_report,
        :timeline_activity_transition,
        :timeline_activity_context,
        :timeline_activity_precondition_summary,
        :timeline_identity,
        :timeline_link,
        :timeline_preservation_report,
        :timeline_dependency_impact_summary,
        :timeline_publication_summary,
        :timeline_diff_summary,
        :timeline_activity_state,
        :timeline_activity_lifecycle_state,
        :timeline_lifecycle_state_summary,
        :timeline_activity_status_state,
        :timeline_activity_approval_state,
        :timeline_status_transition,
        :timeline_approval_transition,
        :timeline_transition_activity_status,
        :timeline_transition_activity_status!,
        :timeline_transition_activity_approval_status,
        :timeline_transition_activity_approval_status!,
        :timeline_apply_lifecycle_event,
        :timeline_apply_lifecycle_event!,
        :timeline_protection_decision,
        :timeline_integrity_report,
        :candidate_rejection_report,
        :timeline_transition_decision,
        :timeline_transition_application,
        :timeline_transition_application_summary,
        :timeline_transition_application_report,
        :timeline_replay_transition_application_report,
        :timeline_transition_selected_activities,
        :timeline_preservation_status
      ],
      cadence_import_statuses: OrbitalDynamics.Policy.cadence_import_statuses(),
      execution_boundaries: @execution_boundaries,
      timeline_integrity_issue_types: @timeline_integrity_issue_types,
      dependency_impact_summary_fields: @dependency_impact_summary_fields,
      dependency_impact_statuses: @dependency_impact_statuses,
      publication_summary_fields: @publication_summary_fields,
      publication_dependency_impact_statuses: @publication_dependency_impact_statuses,
      publication_downstream_invalidation_statuses: @publication_downstream_invalidation_statuses,
      publication_downstream_invalidation_reasons: @publication_downstream_invalidation_reasons,
      publication_statuses: @publication_statuses,
      candidate_rejection_reasons: @candidate_rejection_reasons,
      candidate_rejection_station_capacity_fraction_paths:
        @candidate_rejection_station_capacity_fraction_paths,
      candidate_rejection_station_capacity_value_paths:
        capacity_value_path_metadata(@candidate_rejection_station_capacity_value_paths),
      candidate_rejection_actions: @candidate_rejection_actions,
      command_contact_directions: @command_contact_directions,
      classification_counts: [:contact_count, :command_count],
      identity_fields: [
        :timeline_id,
        :activity_id,
        :activity_type,
        :scenario_id,
        :spacecraft_id,
        :subject_id
      ],
      activity_stable_identity_paths:
        field_path_metadata(OrbitalDynamics.Activity.Normalize.stable_identity_paths()),
      row_semantics: [
        :operational_kind,
        :operational_kind_counts,
        :command_contact_directions,
        :activity_status_aliases,
        :activity_status_counts,
        :approval_status_aliases,
        :approval_status_counts,
        :activity_lighting_field_aliases,
        :unit_interval_activity_field_aliases,
        :required_operator_action,
        :required_operator_action_counts,
        :operator_action_reason,
        :cadence_import_status,
        :cadence_import_status_counts,
        :cadence_import_identity,
        :execution_boundary,
        :timeline_diff_status,
        :timeline_diff_compare_fields,
        :timeline_diff_activity_context_compare_fields,
        :timeline_diff_changed_field_counts,
        :timeline_diff_summary,
        :timeline_diff_summary_status_id_sets,
        :normalized_activity,
        :normalized_activity_list,
        :activity_stable_identity_paths,
        :status_transition,
        :approval_transition,
        :activity_transition,
        :transition_decision,
        :transition_decision_counts,
        :transition_application,
        :transition_application_status,
        :transition_application_status_counts,
        :transition_application_summary,
        :transition_application_timeline_id_sets,
        :transition_application_summary_row_derived_counts,
        :transition_application_report,
        :timeline_revision_identity,
        :idempotent_transition_application_replay,
        :revision_conflict,
        :transition_batch_conflict,
        :status_transition_counts,
        :approval_transition_counts,
        :status_transition_category_counts,
        :approval_transition_category_counts,
        :activity_lifecycle_state,
        :activity_lifecycle_state_transition_decision,
        :activity_lifecycle_state_required_operator_actions,
        :lifecycle_state_summary,
        :lifecycle_state_summary_row_derived_counts,
        :lifecycle_state_summary_transition_decision_counts,
        :lifecycle_state_summary_required_operator_action_counts,
        :lifecycle_state_summary_import_action_counts,
        :lifecycle_state_summary_status_approval_category_counts,
        :lifecycle_state_summary_timeline_id_sets,
        :lifecycle_state_summary_review_routing,
        :lifecycle_state_summary_duplicate_timeline_identity,
        :lifecycle_state_summary_invalid_activity_input,
        :candidate_rejection_report,
        :candidate_rejection_status,
        :candidate_rejection_reason,
        :candidate_rejection_reason_counts,
        :candidate_rejection_routing_id_sets,
        :candidate_rejection_reason_id_sets,
        :candidate_rejection_action_id_sets,
        :candidate_rejection_station_capacity_value_paths,
        :timeline_integrity_report,
        :timeline_integrity_status,
        :timeline_integrity_review_count,
        :timeline_integrity_issue_count,
        :timeline_integrity_issue_type_counts,
        :timeline_integrity_routing_id_sets,
        :timeline_integrity_issue_id_sets,
        :timeline_integrity_issue_type_routing,
        :timeline_integrity_action_routing,
        :dependency_issue_count,
        :exclusivity_issue_count,
        :dependency_impact_summary,
        :dependency_impact_dependent_id_sets,
        :dependency_impact_impacted_source_id_sets,
        :dependency_impact_impacted_dependency_id_sets,
        :dependency_impact_impacted_exclusivity_id_sets,
        :publication_summary,
        :publication_summary_downstream_invalidation,
        :publication_summary_dependency_impact,
        :publication_summary_changed_field_audit,
        :single_activity_transition_integrity_gate,
        :lifecycle_preservation_report,
        :lifecycle_preservation_status,
        :preserve_activity_count,
        :review_change_activity_count,
        :mutable_activity_count,
        :preservation_sensitive_activity_count,
        :protection_decision_counts,
        :protection_category_counts,
        :lifecycle_preservation_routing_id_sets,
        :lifecycle_preservation_category_id_sets,
        :lifecycle_preservation_reason_id_sets,
        :lifecycle_preservation_timeline_id_sets,
        :transition_selected_activities,
        :activity_context,
        :activity_template_provenance,
        :activity_precondition_status,
        :activity_precondition_counts,
        :activity_precondition_types,
        :activity_precondition_rows,
        :product_identity,
        :pointing_context,
        :attitude_context,
        :link_context,
        :thermal_context,
        :data_volume_evidence,
        :downlink_completion_evidence,
        :execution_uncertainty,
        :unit_interval_activity_context_validation,
        :maneuver_success_factor,
        :provider_result_map_value_keys,
        :timeline_link,
        :protection_decision,
        :terminal_exception_review,
        :dependency_activity_ids,
        :exclusive_with_activity_ids,
        :timeline_integrity_review,
        :normalized_timeline_integrity_review,
        :invalid_activity_input_review,
        :duplicate_timeline_identity,
        :station_reservation_context,
        :station_calendar_trust_evidence
      ],
      known_limits: [
        :artifact_level_only,
        :no_schedule_mutation,
        :no_command_execution,
        :derived_identity_when_no_persistent_timeline_id
      ]
    }
  end

  defp capacity_value_path_metadata(paths) do
    Enum.map(paths, fn {unit, path} -> %{unit: unit, path: path} end)
  end

  defp field_alias_metadata(fields) do
    Enum.map(fields, fn {field, aliases} -> %{field: field, aliases: aliases} end)
  end

  defp field_path_metadata(paths) do
    Enum.map(paths, fn {field, path} -> %{field: field, path: path} end)
  end

  @doc """
  Returns the declared model limits for timeline reports.
  """
  def model_limits do
    capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end

  defp provider_direction_aliases do
    OrbitalDynamics.Activity.Normalize.ContactDirectionNormalizationPolicy.provider_direction_aliases()
  end

  defp activity_status_aliases,
    do: OrbitalDynamics.Activity.Lifecycle.activity_status_aliases(:string)

  defp approval_status_aliases,
    do: OrbitalDynamics.Activity.Lifecycle.approval_status_aliases(:string)

  @doc false
  def schema_contract, do: @schema_contract

  @doc false
  def diff_schema_contract, do: @diff_schema_contract

  @doc false
  def diff_summary_schema_contract, do: @diff_summary_schema_contract

  @doc false
  def integrity_report_schema_contract, do: @integrity_report_schema_contract

  @doc false
  def dependency_impact_summary_schema_contract, do: @dependency_impact_summary_schema_contract

  @doc false
  def publication_summary_schema_contract, do: @publication_summary_schema_contract

  @doc false
  def activity_precondition_summary_schema_contract,
    do: @activity_precondition_summary_schema_contract

  @doc false
  def activity_status_state_schema_contract, do: @activity_status_state_schema_contract

  @doc false
  def activity_approval_state_schema_contract, do: @activity_approval_state_schema_contract

  @doc false
  def activity_lifecycle_state_schema_contract, do: @activity_lifecycle_state_schema_contract

  @doc false
  def preservation_report_schema_contract, do: @preservation_report_schema_contract

  @doc false
  def preservation_status_schema_contract, do: @preservation_status_schema_contract

  @doc false
  def lifecycle_state_summary_schema_contract, do: @lifecycle_state_summary_schema_contract

  @doc false
  def transition_application_schema_contract, do: @transition_application_schema_contract

  @doc false
  def transition_application_summary_schema_contract,
    do: @transition_application_summary_schema_contract

  @doc false
  def candidate_rejection_schema_contract, do: @candidate_rejection_schema_contract

  @doc false
  def executed_statuses, do: @executed_statuses

  @doc false
  def candidate_rejection_reasons, do: @candidate_rejection_reasons

  @doc false
  def command_contact_directions, do: @command_contact_directions

  @doc false
  def diff_activity_context_compare_fields, do: @diff_activity_context_compare_fields

  @doc false
  def diff_compare_fields, do: @diff_compare_fields
end
