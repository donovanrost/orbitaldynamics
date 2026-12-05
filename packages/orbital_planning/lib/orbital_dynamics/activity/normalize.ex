defmodule OrbitalDynamics.Activity.Normalize do
  @moduledoc """
  Normalizes planned activities into operational timeline activity rows.

  Accepts `OrbitalDynamics.Activity` structs and string- or atom-keyed maps
  (including provider and cadence-import shapes), validates the lifecycle and
  identity fields, and builds the typed activity payload used by repair,
  approval, review and import code. The facet contexts live in
  `OrbitalDynamics.Activity.Normalize.*` and `OrbitalDynamics.Activity.Facet.*`.
  """

  alias Orbital.Artifact.Encoding

  @executed_statuses OrbitalDynamics.Activity.Lifecycle.executed_statuses(:string)
  @terminal_exception_statuses OrbitalDynamics.Activity.Lifecycle.terminal_exception_statuses(
                                 :string
                               )
  @protected_approval_statuses OrbitalDynamics.Activity.Lifecycle.protected_approval_statuses(
                                 :string
                               )
  @approval_statuses OrbitalDynamics.Activity.Lifecycle.approval_statuses(:string)
  @activity_statuses OrbitalDynamics.Activity.Lifecycle.activity_statuses(:string)
  @stable_id_validation Orbital.Artifact.StableIdValidation
  @provider_result_map_value_keys ~w(result results outcome outcomes status state disposition provider_result provider_results provider_outcome provider_outcomes provider_status provider_state provider_code code reason reasons message messages error errors details metadata provider diagnostics)
  @unit_interval_activity_field_aliases [
    {"contact_success_factor", ["contact_success_factor"]},
    {"command_success_factor", ["command_success_factor"]},
    {"observation_success_factor", ["observation_success_factor"]},
    {"maneuver_success_factor", ["maneuver_success_factor"]},
    {"cloud_cover_fraction", ["cloud_cover_fraction", "cloud_fraction", "cloud_cover"]},
    {"blur_score", ["blur_score", "image_blur_score", "sharpness_loss_fraction"]},
    {"fuel_margin", ["fuel_margin"]},
    {"power_margin", ["power_margin"]},
    {"storage_margin", ["storage_margin", "storage_capacity_margin"]},
    {"downlink_margin", ["downlink_margin"]},
    {"battery_state_of_charge", ["battery_state_of_charge", "battery_soc"]}
  ]
  @activity_stable_identity_paths [
    {"scenario_id", ["scenario_id"]},
    {"ground_station_id", ["ground_station_id"]},
    {"target_id", ["target_id"]},
    {"maneuver_id", ["maneuver_id"]},
    {"spacecraft_id", ["spacecraft_id"]},
    {"resource_id", ["resource_id"]},
    {"collection_id", ["collection_id"]},
    {"collection_id", ["collection"]},
    {"product_id", ["product_id"]},
    {"product_id", ["data_product_id"]},
    {"payload_id", ["payload_id"]},
    {"payload_id", ["payload"]},
    {"instrument_id", ["instrument_id"]},
    {"instrument_id", ["instrument"]},
    {"source_window_id", ["source_window_id"]},
    {"source_window_id", ["source_window", "id"]},
    {"source_window_id", ["metadata", "source_window_id"]},
    {"station_calendar_entry_id", ["station_calendar_entry_id"]},
    {"station_calendar_provider_id", ["station_calendar_provider_id"]},
    {"station_calendar_provider_entry_id", ["station_calendar_provider_entry_id"]},
    {"station_reservation_id", ["station_reservation_id"]},
    {"timeline_id", ["timeline_id"]},
    {"timeline_id", ["persistent_id"]},
    {"timeline_id", ["metadata", "timeline_id"]},
    {"timeline_id", ["metadata", "persistent_id"]}
  ]
  @activity_context_keys ~w(
    approval_status
    approved
    cadence_import
    capacity_fraction
    capacity_pack_capacity_fraction
    contact_result
    command_result
    command_success
    command_window_id
    command_window_type
    command_success_factor
    command_success_factor_source
    collection_id
    collection_latency_objective_count
    collection_latency_objective_ids
    collection_latency_objective_source
    collection_latency_objective_types
    data_volume_mb
    actual_data_volume_mb
    data_volume_completion_fraction
    data_volume_delta_mb
    collection_ends_at_s
    contact_success
    contact_success_factor
    contact_success_factor_source
    cooldown_duration_s
    dependencies
    direction
    ends_at_s
    estimated_data_volume_mb
    estimated_downlink_mb
    estimated_storage_mb
    estimated_throughput_mb
    eclipse_overlap_fraction
    eclipse_overlap_s
    actual_throughput_mb
    planned_delivery_at_s
    actual_delivery_at_s
    max_latency_s
    planned_latency_s
    actual_latency_s
    latency_delta_s
    latency_margin_s
    execution_uncertainty
    exclusivity_group
    ground_station_id
    instrument_id
    locked
    lighting_condition
    lighting_condition_detail
    lighting_condition_model
    lighting_detail_model
    lighting_confidence
    metadata
    maneuver_id
    maneuver_result
    maneuver_success
    maneuver_success_factor
    maneuver_success_factor_source
    observation_result
    observation_success
    observation_success_factor
    observation_success_factor_source
    image_quality_score
    image_quality_status
    image_quality_source
    cloud_cover_fraction
    blur_score
    observation_objective_count
    observation_objective_ids
    observation_objective_source
    observation_objective_types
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
    payload_id
    product_id
    product_ids
    resource_id
    resource_source_quality
    resource_trust_boundary
    resource_trust_boundary_status
    resource_provenance
    resource_blocking_dimension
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
    mode
    incompatible_activity_types
    suppressed_activity_types
    spacecraft_id
    planned_data_volume_mb
    planned_volume_mb
    planned_estimated_throughput_mb
    provenance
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
    actual_data_volume_mb
    actual_volume_mb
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
    feedback_weight
    feedback_weight_source
    required_observations
    schedule_conflict_status
    score
    score_terms
    source_station_calendar_entry
    source_station_calendar_overlaps
    setup_duration_s
    source_window
    source_window_id
    source_window_type
    starts_at_s
    status
    telemetry_confirmation_required
    telemetry_confirmation_status
    station_availability
    station_capacity_fraction
    station_calendar_ambiguous_entry_count
    station_calendar_ambiguous_entry_ids
    station_calendar_directions
    station_calendar_entry_ambiguous
    station_calendar_entry_id
    station_calendar_provider_id
    station_calendar_provider_entry_id
    station_calendar_overlap_availabilities
    station_calendar_overlap_count
    station_calendar_overlap_entry_ids
    station_calendar_reservation_expires_at_s
    station_calendar_reservation_ids
    station_calendar_reservation_overlap_count
    station_calendar_reservation_statuses
    station_calendar_reserved_by
    station_calendar_status
    station_calendar_trust_boundary_status
    station_contention_status
    station_reservation_expires_at_s
    station_reservation_id
    station_reservation_match_status
    station_reservation_status
    station_reserved_by
    target_priority
    target_priority_objective_ids
    target_priority_objective_type
    target_priority_source
    target_id
    throughput_model
    trust_boundary
    transition_application_provenance
  )

  defp normalized_token(value) do
    OrbitalDynamics.Timeline.CandidateRejectionConditionPolicy.normalized_token(value)
  end

  defp normalize_activity_input({activity, sequence}, opts) do
    OrbitalDynamics.Activity.Normalize.InputNormalization.normalize(
      {activity, sequence},
      opts,
      &activity_to_map/1,
      &activity_input_issue/1,
      &invalid_activity_input_row/3,
      &normalize_valid_activity/2
    )
  end

  @doc false
  def activity_input_to_map(activity, sequence) do
    OrbitalDynamics.Activity.Normalize.InputNormalization.to_map(
      activity,
      sequence,
      &activity_to_map/1,
      &activity_input_issue/1,
      &invalid_activity_input_row/3
    )
  end

  defp activity_input_issue(activity) do
    OrbitalDynamics.Activity.Normalize.InputPolicy.issue(
      activity,
      @activity_statuses,
      @approval_statuses,
      @unit_interval_activity_field_aliases,
      @activity_stable_identity_paths,
      &activity_status/1,
      &activity_approval_status/1,
      &Encoding.numeric_value/1,
      &stable_activity_id?/1
    )
  end

  @doc false
  def stable_activity_id?(id) do
    OrbitalDynamics.Timeline.StableIdentifierPolicy.valid?(id, @stable_id_validation)
  end

  defp invalid_activity_input_row(source_activity, sequence, reason) do
    OrbitalDynamics.Activity.Normalize.InvalidRow.build(
      source_activity,
      sequence,
      reason,
      &stable_activity_id?/1,
      &issue/2,
      &Encoding.compact_map/1
    )
  end

  @doc """
  Builds one deterministic timeline row.
  """
  def operational_timeline_row(activity, sequence) when is_integer(sequence) and sequence > 0 do
    activity = activity_to_map(activity)
    timeline_identity = timeline_identity(activity)
    source_window = Map.get(activity, "source_window", %{})
    operational_kind = operational_kind(activity)
    cadence_import = cadence_import(activity)
    cadence_import_status = cadence_import_status(activity, operational_kind)
    precondition_summary = activity_precondition_row_summary(activity)

    {required_operator_action, operator_action_reason} =
      required_operator_action(activity, operational_kind, cadence_import_status)

    %{
      "id" => "timeline_row:#{sequence}:#{activity_id(activity)}",
      "activity_id" => activity_id(activity),
      "timeline_id" => Map.get(timeline_identity, "timeline_id"),
      "scenario_id" => Map.get(activity, "scenario_id"),
      "activity_type" => Map.get(activity, "type"),
      "status" => activity_status(activity),
      "approval_status" => activity_approval_status(activity),
      "activity_template" => activity_template_provenance(activity),
      "locked" => activity_locked?(activity),
      "allow_overlap" => activity_allow_overlap(activity),
      "operational_kind" => operational_kind,
      "required_operator_action" => required_operator_action,
      "operator_action_reason" => operator_action_reason,
      "precondition_status" => precondition_summary["precondition_status"],
      "blocked_precondition_count" => precondition_summary["blocked_precondition_count"],
      "review_precondition_count" => precondition_summary["review_precondition_count"],
      "blocked_precondition_types" => precondition_summary["blocked_precondition_types"],
      "review_precondition_types" => precondition_summary["review_precondition_types"],
      "preconditions" => precondition_summary["preconditions"],
      "execution_boundary" => "planned_not_commanded",
      "cadence_import_status" => cadence_import_status,
      "starts_at_s" => activity_start(activity),
      "ends_at_s" => activity_end(activity),
      "setup_duration_s" => activity_operational_hint_number(activity, "setup_duration_s"),
      "cooldown_duration_s" => activity_operational_hint_number(activity, "cooldown_duration_s"),
      "telemetry_confirmation_required" =>
        activity_operational_hint_boolean(activity, [
          "telemetry_confirmation_required",
          "telemetry_confirmation_required?"
        ]),
      "telemetry_confirmation_status" =>
        activity_operational_hint_string(activity, "telemetry_confirmation_status"),
      "direction" => Map.get(activity, "direction"),
      "spacecraft_id" => Map.get(activity, "spacecraft_id"),
      "ground_station_id" => Map.get(activity, "ground_station_id"),
      "target_id" => Map.get(activity, "target_id"),
      "contact_result" => provider_result_artifact_value(Map.get(activity, "contact_result")),
      "command_result" => provider_result_artifact_value(Map.get(activity, "command_result")),
      "station_availability" => Map.get(activity, "station_availability"),
      "schedule_conflict_status" => activity_schedule_conflict_status(activity),
      "exclusivity_group" => Map.get(activity, "exclusivity_group"),
      "dependency_activity_ids" => dependency_activity_ids(activity),
      "dependency_timeline_ids" => dependency_timeline_ids(activity),
      "exclusive_with_activity_ids" => exclusive_with_activity_ids(activity),
      "exclusive_with_timeline_ids" => exclusive_with_timeline_ids(activity),
      "duplicate_dependency_activity_ids" => duplicate_dependency_activity_ids(activity),
      "duplicate_dependency_timeline_ids" => duplicate_dependency_timeline_ids(activity),
      "duplicate_exclusivity_activity_ids" => duplicate_exclusivity_activity_ids(activity),
      "duplicate_exclusivity_timeline_ids" => duplicate_exclusivity_timeline_ids(activity),
      "source_window_id" => activity_source_window_id(activity),
      "source_window_type" => activity_source_window_type(activity),
      "cadence_import_type" => Map.get(cadence_import, "activity_type"),
      "cadence_import_id" => Map.get(cadence_import, "external_id"),
      "cadence_import_contract" => Map.get(cadence_import, "schema_contract"),
      "cadence_import_provider" => Map.get(cadence_import, "provider"),
      "cadence_import_adapter" => Map.get(cadence_import, "adapter"),
      "cadence_import_adapter_version" => Map.get(cadence_import, "adapter_version"),
      "cadence_import_trust_boundary" =>
        Map.get(cadence_import, "trust_boundary") ||
          get_in(cadence_import, ["provenance", "trust_boundary"]),
      "cadence_import_provenance" => Map.get(cadence_import, "provenance"),
      "has_source_window" =>
        map_size(source_window) > 0 or not is_nil(activity_source_window_id(activity)),
      "has_cadence_import" =>
        is_map(Map.get(activity, "cadence_import")) and not invalid_cadence_import?(activity),
      "timeline_identity" => timeline_identity,
      "activity_context" => activity_context(activity)
    }
    |> Map.merge(invalid_cadence_import_context(activity))
    |> Map.merge(activity_product_context(activity))
    |> Map.merge(activity_pointing_context(activity))
    |> Map.merge(activity_attitude_context(activity))
    |> Map.merge(activity_link_context(activity))
    |> Map.merge(activity_command_authority_context(activity))
    |> Map.merge(activity_lighting_context(activity))
    |> Map.merge(activity_thermal_context(activity))
    |> Map.merge(activity_throughput_context(activity))
    |> Map.merge(activity_resource_context(activity))
    |> Map.merge(activity_execution_uncertainty_context(activity))
    |> Map.merge(activity_command_window_context(activity))
    |> Map.merge(station_calendar_context(activity))
    |> Encoding.compact_map()
  end

  @doc "Provider result keys whose map values are searched for failure evidence."
  def provider_result_map_value_keys, do: @provider_result_map_value_keys

  @doc "Unit-interval activity fields and their aliases."
  def unit_interval_field_aliases, do: @unit_interval_activity_field_aliases

  @doc "Activity fields that carry stable identifiers, with their paths."
  def stable_identity_paths, do: @activity_stable_identity_paths

  @doc """
  Normalizes one planned activity into the operational timeline activity shape.

  The result is report-row compatible but omits the report-row ID, making it a
  reusable typed activity payload for repair, approval, review, and import code.
  """
  def normalize_activity(activity, opts \\ [])

  def normalize_activity(activity, opts) when is_map(activity) do
    sequence = Keyword.get(opts, :sequence, 1)

    case activity_input_to_map(activity, sequence) do
      {:ok, activity} -> normalize_valid_activity(activity, opts)
      {:error, row} -> Map.drop(row, ["id"])
    end
  end

  def normalize_activity(_activity, _opts),
    do: raise(ArgumentError, "activity must be a map or an OrbitalDynamics.Activity struct")

  defp normalize_valid_activity(activity, opts) do
    sequence = Keyword.get(opts, :sequence, 1)
    activity = activity_to_map(activity)
    protection_decision = valid_protection_decision(activity, opts)

    activity
    |> operational_timeline_row(sequence)
    |> Map.drop(["id"])
    |> Map.merge(%{
      "approved" => activity_approved?(activity),
      "activity_context" => activity_context(activity),
      "protection_decision" => protection_decision["protection_decision"],
      "protection_category" => protection_decision["protection_category"],
      "protection_reason" => protection_decision["reason"]
    })
    |> Encoding.compact_map()
    |> maybe_preserve_transition_application_provenance(activity)
  end

  @doc """
  Normalizes planned activities into reusable operational timeline activity rows.

  Unlike `operational_report/2`, this returns only the typed activity payloads.
  Duplicate timeline identities are still annotated so downstream repair,
  approval, review, and import code cannot accidentally treat a derived or
  provider-supplied timeline ID as unique. Timeline integrity checks are also
  applied to dependency ordering and exclusivity overlaps; missing dependency
  checks are opt-in through `validate_missing_dependencies?: true`.
  """
  def normalize_activities(activities, opts \\ [])

  def normalize_activities(activities, opts) when is_list(activities) do
    validate_missing_dependencies? = Keyword.get(opts, :validate_missing_dependencies?, false)

    activities
    |> Enum.with_index(1)
    |> Enum.map(&normalize_activity_input(&1, opts))
    |> annotate_duplicate_timeline_identity_rows()
    |> annotate_timeline_integrity_rows(validate_missing_dependencies?)
  end

  def normalize_activities(_activities, _opts),
    do: raise(ArgumentError, "activities must be a list")

  @doc """
  Returns persistent or derived timeline identity for an activity.
  """
  def timeline_identity(activity) do
    case activity_input_to_map(activity, 1) do
      {:ok, activity} ->
        valid_timeline_identity(activity)

      {:error, row} ->
        row["timeline_identity"]
    end
  end

  @doc """
  Returns the durable operational context that repair, approval, review, and
  import artifacts can carry without embedding an entire activity payload.
  """
  def activity_context(activity) do
    case activity_input_to_map(activity, 1) do
      {:ok, activity} ->
        valid_activity_context(activity)

      {:error, row} ->
        row
        |> Map.take([
          "timeline_identity",
          "invalid_activity_input",
          "invalid_activity_input_reason",
          "source_activity"
        ])
        |> Encoding.compact_map()
    end
  end

  @doc false
  def valid_timeline_identity(activity) do
    activity = activity_to_map(activity)

    %{
      "timeline_id" => activity_timeline_id(activity),
      "activity_id" => activity_id(activity),
      "activity_type" => activity["type"],
      "scenario_id" => activity["scenario_id"],
      "subject_id" => activity_subject_id(activity),
      "source_window_id" => activity_source_window_id(activity)
    }
    |> Enum.reject(fn {_key, value} -> value in [nil, ""] end)
    |> Map.new()
  end

  defp valid_activity_context(activity) do
    activity = activity_to_map(activity)

    activity
    |> Map.take(@activity_context_keys)
    |> Map.drop([
      "setup_duration_s",
      "cooldown_duration_s",
      "telemetry_confirmation_required",
      "telemetry_confirmation_status"
    ])
    |> drop_invalid_activity_context_cadence_import(activity)
    |> Enum.reject(fn {_key, value} -> value in [nil, []] end)
    |> Map.new()
    |> Map.merge(activity_lifecycle_context(activity))
    |> Map.merge(invalid_cadence_import_context(activity))
    |> Map.merge(activity_timing_context(activity))
    |> Map.merge(activity_operational_hint_context(activity))
    |> Map.merge(activity_source_window_context(activity))
    |> Map.merge(activity_product_context(activity))
    |> Map.merge(activity_observation_quality_context(activity))
    |> Map.merge(activity_throughput_context(activity))
    |> Map.merge(activity_attitude_context(activity))
    |> Map.merge(activity_link_context(activity))
    |> Map.merge(activity_lighting_context(activity))
    |> Map.merge(activity_thermal_context(activity))
    |> Map.merge(activity_resource_context(activity))
    |> Map.merge(activity_command_authority_context(activity))
    |> Map.merge(activity_execution_uncertainty_context(activity))
    |> Map.merge(activity_feedback_context(activity))
    |> Map.merge(activity_command_window_context(activity))
    |> Map.merge(station_calendar_context(activity))
    |> Map.merge(activity_dependency_context(activity))
    |> Map.merge(activity_template_context(activity))
    |> Map.put("timeline_identity", valid_timeline_identity(activity))
  end

  defp activity_template_context(activity) do
    OrbitalDynamics.Activity.Normalize.TemplateProvenancePolicy.activity_template_context(
      activity
    )
  end

  defp activity_template_provenance(activity) do
    OrbitalDynamics.Activity.Normalize.TemplateProvenancePolicy.activity_template_provenance(
      activity
    )
  end

  defp activity_lifecycle_context(activity) do
    OrbitalDynamics.Activity.Normalize.LifecycleContext.build(activity)
  end

  defp activity_command_authority_context(activity) do
    OrbitalDynamics.Activity.Normalize.CommandAuthorityContext.build(activity)
  end

  defp activity_timing_context(activity) do
    OrbitalDynamics.Activity.Normalize.SchedulingCoordinateContext.timing(activity)
  end

  defp activity_operational_hint_context(activity) do
    OrbitalDynamics.Activity.Normalize.OperationalHintContext.build(activity)
  end

  defp activity_operational_hint_number(activity, key) do
    OrbitalDynamics.Activity.Normalize.OperationalHintContext.number(activity, key)
  end

  defp activity_operational_hint_boolean(activity, keys) do
    OrbitalDynamics.Activity.Normalize.OperationalHintContext.boolean(activity, keys)
  end

  defp activity_operational_hint_string(activity, key) do
    OrbitalDynamics.Activity.Normalize.OperationalHintContext.string(activity, key)
  end

  defp activity_source_window_context(activity) do
    OrbitalDynamics.Activity.Normalize.SchedulingCoordinateContext.source_window(activity)
  end

  @doc false
  def activity_dependency_context(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.build(activity, @stable_id_validation)
  end

  defp activity_feedback_context(activity) do
    OrbitalDynamics.Activity.Normalize.FeedbackContext.build(
      activity,
      @provider_result_map_value_keys
    )
  end

  defp activity_product_context(activity) do
    OrbitalDynamics.Activity.Normalize.ProductDeliveryContext.build(
      activity,
      @stable_id_validation
    )
  end

  defp activity_observation_quality_context(activity) do
    OrbitalDynamics.Activity.Normalize.ObservationEvidenceContext.quality(activity)
  end

  defp activity_pointing_context(activity) do
    OrbitalDynamics.Activity.Normalize.OrientationContext.pointing(
      activity,
      @stable_id_validation
    )
  end

  defp activity_attitude_context(activity) do
    OrbitalDynamics.Activity.Normalize.OrientationContext.attitude(
      activity,
      @stable_id_validation
    )
  end

  defp activity_thermal_context(activity) do
    OrbitalDynamics.Activity.Normalize.ThermalContext.build(activity, @stable_id_validation)
  end

  defp activity_lighting_context(activity) do
    OrbitalDynamics.Activity.Normalize.ObservationEvidenceContext.lighting(activity)
  end

  defp activity_resource_context(activity) do
    OrbitalDynamics.Activity.Normalize.ResourceContext.build(activity)
  end

  @doc false
  def activity_precondition_row_summary(activity) do
    OrbitalDynamics.Activity.Normalize.PreconditionContext.build(
      activity,
      first_boolean: &first_boolean/2,
      first_value: &first_value/2,
      encode_value: &Encoding.encode_scalar/1,
      first_number: &first_number/2,
      first_scalar_string: &first_scalar_string/2,
      normalized_token: &normalized_token/1,
      activity_template_provenance: &activity_template_provenance/1,
      stringify_keys: &Encoding.stringify_keys/1,
      normalize_id_list: &normalize_id_list/2,
      compact_map: &Encoding.compact_map/1,
      unit_interval_activity_field_aliases: @unit_interval_activity_field_aliases
    )
  end

  defp activity_throughput_context(activity) do
    OrbitalDynamics.Activity.Facet.ThroughputContext.build(
      activity,
      first_number: &first_number/2,
      first_value: &first_value/2,
      stringify_keys: &Encoding.stringify_keys/1,
      delta: &delta/2,
      completion_fraction: &completion_fraction/2,
      compact_map: &Encoding.compact_map/1
    )
  end

  defp activity_link_context(activity) do
    OrbitalDynamics.Activity.Normalize.LinkContext.build(activity)
  end

  defp activity_execution_uncertainty_context(activity) do
    OrbitalDynamics.Activity.Facet.ExecutionUncertaintyContext.build(
      activity,
      stringify_keys: &Encoding.stringify_keys/1,
      numeric_value: &Encoding.numeric_value/1,
      numeric_triplet: &numeric_triplet/1,
      vector_norm: &vector_norm/1,
      compact_map: &Encoding.compact_map/1
    )
  end

  defp activity_command_window_context(activity) do
    OrbitalDynamics.Activity.Facet.CommandWindowContext.build(
      activity,
      activity_id: &activity_id/1,
      compact_map: &Encoding.compact_map/1
    )
  end

  defp numeric_triplet(value) do
    OrbitalDynamics.Activity.Normalize.NumericValuePolicy.numeric_triplet(value)
  end

  defp vector_norm(value) do
    OrbitalDynamics.Activity.Normalize.NumericValuePolicy.vector_norm(value)
  end

  defp station_calendar_context(activity) do
    OrbitalDynamics.Activity.Facet.StationCalendarContext.build(
      activity,
      numeric_value: &Encoding.numeric_value/1,
      encode_value: &Encoding.encode_scalar/1,
      stable_id_value: &stable_id_value/1,
      normalize_id_list: &normalize_id_list/2,
      compact_map: &Encoding.compact_map/1
    )
  end

  @doc false
  def valid_protection_decision(activity, opts) do
    activity = activity_to_map(activity)

    status =
      opts
      |> Keyword.get(:realized_status, activity_status(activity))
      |> normalize_lifecycle_value()

    preserve_approved? = Keyword.get(opts, :preserve_approved?, true)
    preserve_executed? = Keyword.get(opts, :preserve_executed?, true)
    allow_locked_changes? = Keyword.get(opts, :allow_locked_changes?, false)

    base =
      %{
        "activity_id" => activity_id(activity),
        "timeline_id" => activity_timeline_id(activity),
        "status" => status,
        "approval_status" => activity_approval_status(activity),
        "locked" => activity_locked?(activity),
        "approved" => activity_approved?(activity),
        "timeline_identity" => timeline_identity(activity)
      }
      |> Encoding.compact_map()

    decision =
      cond do
        activity["invalid_activity_input"] == true ->
          %{
            "protection_decision" => "review_change",
            "protection_category" => "invalid_activity_input",
            "reason" => activity["invalid_activity_input_reason"] || "invalid_activity_input"
          }

        unsupported_activity_status?(status) ->
          %{
            "protection_decision" => "review_change",
            "protection_category" => "unsupported_status",
            "reason" => "unsupported_realized_status"
          }

        preserve_executed? and executed_status?(status) ->
          %{
            "protection_decision" => "preserve",
            "protection_category" => "executed",
            "reason" => "activity_already_#{status}"
          }

        protected_by_lock_or_approval?(activity) and preserve_approved? and
          not allow_locked_changes? and
            repairable_status?(status) ->
          %{
            "protection_decision" => "review_change",
            "protection_category" => "locked_or_approved",
            "reason" => "realized_status_#{status}_requires_repair_review"
          }

        protected_by_lock_or_approval?(activity) and preserve_approved? and
            not allow_locked_changes? ->
          %{
            "protection_decision" => "preserve",
            "protection_category" => "locked_or_approved",
            "reason" => "activity_locked_or_approved"
          }

        protected_by_lock_or_approval?(activity) and allow_locked_changes? ->
          %{
            "protection_decision" => "review_change",
            "protection_category" => "locked_or_approved",
            "reason" => "locked_or_approved_changes_allowed_with_review"
          }

        true ->
          %{
            "protection_decision" => "mutable",
            "protection_category" => "none",
            "reason" => "no_timeline_protection"
          }
      end

    Map.merge(base, decision)
  end

  defp maybe_preserve_transition_application_provenance(row, activity) do
    OrbitalDynamics.Timeline.TransitionApplicationActivityPolicy.maybe_preserve_transition_application_provenance(
      row,
      activity
    )
  end

  @doc false
  def annotate_duplicate_timeline_identity_rows(rows) do
    OrbitalDynamics.Timeline.DuplicateTimelineIdentityAnnotation.annotate(rows)
  end

  @doc false
  def annotate_timeline_integrity_rows(rows, validate_missing_dependencies?) do
    OrbitalDynamics.Timeline.IntegrityAnnotation.annotate(
      rows,
      validate_missing_dependencies?,
      issue: &issue/2,
      list_value: &list_value/2,
      compact_map: &Encoding.compact_map/1
    )
  end

  defp issue(type, fields) do
    OrbitalDynamics.Timeline.IntegrityIssuePolicy.issue(type, fields)
  end

  defp operational_kind(activity) do
    OrbitalDynamics.Timeline.OperationalRowClassificationPolicy.operational_kind(activity)
  end

  defp cadence_import_status(activity, operational_kind) do
    OrbitalDynamics.Timeline.OperationalActionPolicy.cadence_import_status(
      activity,
      operational_kind,
      &invalid_cadence_import?/1
    )
  end

  defp required_operator_action(activity, operational_kind, cadence_import_status) do
    OrbitalDynamics.Timeline.OperationalActionPolicy.required_operator_action(
      activity,
      operational_kind,
      cadence_import_status,
      @terminal_exception_statuses,
      @executed_statuses,
      &activity_status/1,
      &activity_approval_status/1,
      &activity_schedule_conflict_status/1,
      &provider_execution_failure_reason/2,
      &cadence_import_issue/1,
      &activity_locked?/1
    )
  end

  defp provider_execution_failure_reason(activity, kind) do
    OrbitalDynamics.Activity.Facet.ProviderResult.execution_failure_reason(
      activity,
      kind,
      @provider_result_map_value_keys
    )
  end

  defp provider_result_artifact_value(result) do
    OrbitalDynamics.Activity.Facet.ProviderResult.artifact_value(
      result,
      @provider_result_map_value_keys
    )
  end

  defp cadence_import(activity) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.cadence_import(
      activity,
      &stable_activity_id?/1
    )
  end

  defp invalid_cadence_import?(activity) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.invalid_cadence_import?(
      activity,
      &stable_activity_id?/1
    )
  end

  defp invalid_cadence_import_context(activity) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.invalid_cadence_import_context(
      activity,
      &stable_activity_id?/1,
      &Encoding.encode_scalar/1
    )
  end

  defp cadence_import_issue(cadence_import) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.cadence_import_issue(
      cadence_import,
      &stable_activity_id?/1
    )
  end

  defp drop_invalid_activity_context_cadence_import(context, activity) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.drop_invalid_activity_context_cadence_import(
      context,
      activity,
      &stable_activity_id?/1
    )
  end

  @doc false
  def activity_to_map(%OrbitalDynamics.Activity{} = activity) do
    activity
    |> OrbitalDynamics.Activity.to_map()
    |> activity_to_map()
  end

  @doc false
  def activity_to_map(%{} = activity) do
    activity
    |> Encoding.stringify_keys()
    |> normalize_activity_row_aliases()
    |> normalize_spacecraft_id()
    |> normalize_target_id()
    |> normalize_station_id()
    |> normalize_activity_time("starts_at_s", "start_s")
    |> normalize_activity_time("ends_at_s", "end_s")
    |> normalize_activity_direction()
    |> normalize_station_calendar_status_fields()
    |> normalize_numeric_activity_fields()
    |> normalize_source_window()
    |> normalize_cadence_import()
    |> normalize_activity_type_alias()
    |> normalize_provider_downlink_activity()
    |> normalize_direction_contact_activity()
  end

  defp normalize_activity_row_aliases(activity) do
    OrbitalDynamics.Activity.Normalize.RowAliasPolicy.normalize(activity)
  end

  defp normalize_source_window(activity) do
    OrbitalDynamics.Timeline.SourceWindowNormalizationPolicy.normalize(
      activity,
      &put_new_present/3
    )
  end

  defp put_new_present(activity, key, value) do
    OrbitalDynamics.Activity.Normalize.RowAliasPolicy.put_new_present(activity, key, value)
  end

  defp normalize_cadence_import(activity) do
    OrbitalDynamics.Timeline.CadenceImportPolicy.normalize(activity, &put_new_present/3)
  end

  defp normalize_station_calendar_status_fields(activity) do
    OrbitalDynamics.Activity.Normalize.StationCalendarStatusNormalizationPolicy.normalize(
      activity
    )
  end

  defp normalize_spacecraft_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityNormalizationPolicy.normalize_spacecraft_id(
      activity
    )
  end

  defp normalize_station_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityNormalizationPolicy.normalize_station_id(activity)
  end

  defp normalize_target_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityNormalizationPolicy.normalize_target_id(activity)
  end

  defp normalize_activity_time(activity, canonical_key, alternate_key) do
    OrbitalDynamics.Activity.Normalize.NumericNormalizationPolicy.normalize_time(
      activity,
      canonical_key,
      alternate_key,
      &Encoding.numeric_value/1
    )
  end

  defp normalize_activity_direction(activity) do
    OrbitalDynamics.Activity.Normalize.ContactDirectionNormalizationPolicy.normalize_activity(
      activity,
      &Encoding.encode_scalar/1
    )
  end

  defp normalize_numeric_activity_fields(activity) do
    OrbitalDynamics.Activity.Normalize.NumericNormalizationPolicy.normalize(
      activity,
      &Encoding.numeric_value/1
    )
  end

  defp normalize_provider_downlink_activity(activity) do
    OrbitalDynamics.Activity.Normalize.ProviderContactNormalizationPolicy.normalize_provider_downlink(
      activity
    )
  end

  defp normalize_direction_contact_activity(activity) do
    OrbitalDynamics.Activity.Normalize.ProviderContactNormalizationPolicy.normalize_direction_contact(
      activity
    )
  end

  defp normalize_activity_type_alias(activity) do
    OrbitalDynamics.Activity.Normalize.ProviderContactNormalizationPolicy.normalize_type_alias(
      activity
    )
  end

  @doc false
  def activity_status(activity), do: OrbitalDynamics.Activity.Lifecycle.row_status(activity)

  @doc false
  def activity_approval_status(activity),
    do: OrbitalDynamics.Activity.Lifecycle.row_approval_status(activity)

  defp normalize_lifecycle_value(value),
    do: OrbitalDynamics.Activity.Lifecycle.normalize_token(value)

  @doc false
  def activity_locked?(activity) do
    OrbitalDynamics.Activity.Normalize.BooleanPolicy.locked?(activity)
  end

  defp activity_allow_overlap(activity) do
    OrbitalDynamics.Activity.Normalize.BooleanPolicy.allow_overlap(activity)
  end

  defp activity_approved?(activity) do
    OrbitalDynamics.Activity.Normalize.BooleanPolicy.approved?(
      activity,
      &activity_approval_status/1,
      @protected_approval_statuses
    )
  end

  defp protected_by_lock_or_approval?(activity) do
    OrbitalDynamics.Timeline.ApprovalProtectionPolicy.protected_by_lock_or_approval?(
      activity,
      &activity_locked?/1,
      &activity_approved?/1
    )
  end

  @doc false
  def executed_status?(status), do: status in @executed_statuses

  @doc false
  def repairable_status?(status), do: OrbitalDynamics.Activity.Lifecycle.repairable?(status)

  defp activity_schedule_conflict_status(activity) do
    OrbitalDynamics.Timeline.ScheduleConflictPolicy.status(activity)
  end

  @doc false
  def list_value(value, key) do
    OrbitalDynamics.Timeline.CollectionValuePolicy.list_value(value, key)
  end

  @doc false
  def unsupported_activity_status?(status),
    do: OrbitalDynamics.Activity.Lifecycle.unsupported_activity_status?(status)

  @doc false
  def delta(replacement, source) do
    OrbitalDynamics.Activity.Normalize.MetricCalculationPolicy.delta(replacement, source)
  end

  defp completion_fraction(actual, planned) do
    OrbitalDynamics.Activity.Normalize.MetricCalculationPolicy.completion_fraction(
      actual,
      planned
    )
  end

  @doc false
  def activity_timeline_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityPolicy.timeline_id(
      activity,
      &activity_start/1,
      &Encoding.encode_scalar/1
    )
  end

  defp activity_subject_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityPolicy.subject_id(activity)
  end

  defp activity_source_window_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityPolicy.source_window_id(activity)
  end

  defp activity_source_window_type(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityPolicy.source_window_type(activity)
  end

  defp dependency_activity_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.dependency_activity_ids(
      activity,
      @stable_id_validation
    )
  end

  defp duplicate_dependency_activity_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.duplicate_dependency_activity_ids(
      activity,
      @stable_id_validation
    )
  end

  defp dependency_timeline_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.dependency_timeline_ids(
      activity,
      @stable_id_validation
    )
  end

  defp duplicate_dependency_timeline_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.duplicate_dependency_timeline_ids(
      activity,
      @stable_id_validation
    )
  end

  defp exclusive_with_activity_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.exclusive_with_activity_ids(
      activity,
      @stable_id_validation
    )
  end

  defp duplicate_exclusivity_activity_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.duplicate_exclusivity_activity_ids(
      activity,
      @stable_id_validation
    )
  end

  defp exclusive_with_timeline_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.exclusive_with_timeline_ids(
      activity,
      @stable_id_validation
    )
  end

  defp duplicate_exclusivity_timeline_ids(activity) do
    OrbitalDynamics.Activity.Normalize.RelationshipContext.duplicate_exclusivity_timeline_ids(
      activity,
      @stable_id_validation
    )
  end

  defp first_value(activity, keys) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_value(activity, keys)
  end

  @doc false
  def first_number(activity, keys) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_number(
      activity,
      keys,
      &Encoding.numeric_value/1
    )
  end

  @doc false
  def first_scalar_string(activity, keys) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  @doc false
  def first_boolean(activity, keys) do
    OrbitalDynamics.Activity.Normalize.BooleanPolicy.first_boolean(activity, keys)
  end

  defp normalize_id_list(value, map_keys) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.normalize(
      value,
      map_keys,
      &stable_activity_id?/1
    )
  end

  @doc false
  def stable_id_value(value) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.stable_id_value(
      value,
      &stable_activity_id?/1
    )
  end

  defp activity_start(activity) do
    OrbitalDynamics.Activity.Normalize.TimingPolicy.start(activity)
  end

  defp activity_end(activity) do
    OrbitalDynamics.Activity.Normalize.TimingPolicy.end_time(activity)
  end

  @doc false
  def activity_id(activity) do
    OrbitalDynamics.Activity.Normalize.IdentityPolicy.activity_id(
      activity,
      &Encoding.encode_scalar/1
    )
  end
end
