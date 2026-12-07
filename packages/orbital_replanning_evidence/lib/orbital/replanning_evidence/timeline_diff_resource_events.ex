defmodule Orbital.ReplanningEvidence.TimelineDiffResourceEvents do
  @moduledoc """
  Resource margin, availability, identity and station-throughput pressure events for timeline-diff rows.
  """

  alias Orbital.CampaignEvidence.RowFields

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.Feedback.Normalization, as: FeedbackNormalization

  alias Orbital.ReplanningEvidence.ContactThroughputFields
  alias Orbital.ReplanningEvidence.FeedbackNumericValues
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.StrategyPolicyNormalization
  alias Orbital.ReplanningEvidence.TimelineDiffCommandFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffContact.FeedbackEvents,
    as: TimelineDiffContactFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffDownlinkFeedbackEvents
  alias Orbital.ReplanningEvidence.TimelineDiffFields
  alias Orbital.ReplanningEvidence.TimelineDiffManeuverFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.FeedbackEvents,
    as: TimelineDiffObservationFeedbackEvents

  defp evidence(row) do
    [
      side_resource_margin_evidence(row, "source"),
      row,
      side_resource_margin_evidence(row, "replacement")
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      evidence =
        evidence
        |> Encoding.stringify_keys()
        |> FeedbackNormalization.normalize_resource_margin_aliases()
        |> Encoding.compact_map()

      Map.merge(merged, evidence)
    end)
  end

  defp threshold(evidence, policy, field) do
    field
    |> threshold_keys()
    |> Enum.map(
      &(ScalarValues.numeric_or_nil(evidence[&1]) ||
          ScalarValues.numeric_or_nil(policy[&1]))
    )
    |> Enum.find(&is_number/1)
  end

  defp spacecraft_id(row, evidence) do
    evidence["spacecraft_id"] ||
      row["spacecraft_id"] ||
      row["scenario_id"] ||
      get_in(row, ["replacement_activity_context", "spacecraft_id"]) ||
      get_in(row, ["replacement_activity_context", "scenario_id"]) ||
      get_in(row, ["source_activity_context", "spacecraft_id"]) ||
      get_in(row, ["source_activity_context", "scenario_id"])
  end

  defp side_resource_margin_evidence(row, side) do
    context = Encoding.stringify_keys(row["#{side}_activity_context"] || %{})

    context
    |> RowFields.put_default_if_present(
      "spacecraft_id",
      row["#{side}_spacecraft_id"]
    )
    |> RowFields.put_default_if_present("fuel_margin", row["#{side}_fuel_margin"])
    |> RowFields.put_default_if_present(
      "fuel_margin_threshold",
      row["#{side}_fuel_margin_threshold"]
    )
    |> RowFields.put_default_if_present("power_margin", row["#{side}_power_margin"])
    |> RowFields.put_default_if_present(
      "battery_state_of_charge",
      row["#{side}_battery_state_of_charge"]
    )
    |> RowFields.put_default_if_present(
      "power_margin_threshold",
      row["#{side}_power_margin_threshold"]
    )
    |> RowFields.put_default_if_present(
      "storage_margin",
      row["#{side}_storage_margin"]
    )
    |> RowFields.put_default_if_present(
      "storage_margin_threshold",
      row["#{side}_storage_margin_threshold"]
    )
    |> RowFields.put_default_if_present(
      "downlink_margin",
      row["#{side}_downlink_margin"]
    )
    |> RowFields.put_default_if_present(
      "downlink_capacity_margin",
      row["#{side}_downlink_capacity_margin"]
    )
    |> RowFields.put_default_if_present(
      "downlink_margin_threshold",
      row["#{side}_downlink_margin_threshold"]
    )
    |> RowFields.put_default_if_present(
      "downlink_capacity_margin_threshold",
      row["#{side}_downlink_capacity_margin_threshold"]
    )
    |> RowFields.put_default_if_present(
      "thermal_margin_c",
      row["#{side}_thermal_margin_c"]
    )
    |> RowFields.put_default_if_present(
      "thermal_margin_c_threshold",
      row["#{side}_thermal_margin_c_threshold"]
    )
    |> RowFields.put_default_if_present(
      "thermal_margin_threshold",
      row["#{side}_thermal_margin_threshold"]
    )
    |> RowFields.put_default_if_present(
      "temperature_c",
      row["#{side}_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "actual_temperature_c",
      row["#{side}_actual_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "measured_temperature_c",
      row["#{side}_measured_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "planned_temperature_c",
      row["#{side}_planned_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "min_operating_temperature_c",
      row["#{side}_min_operating_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "max_operating_temperature_c",
      row["#{side}_max_operating_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "minimum_operating_temperature_c",
      row["#{side}_minimum_operating_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "maximum_operating_temperature_c",
      row["#{side}_maximum_operating_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "min_temperature_c",
      row["#{side}_min_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "max_temperature_c",
      row["#{side}_max_temperature_c"]
    )
    |> RowFields.put_default_if_present(
      "thermal_status",
      row["#{side}_thermal_status"]
    )
    |> RowFields.put_default_if_present(
      "thermal_model",
      row["#{side}_thermal_model"]
    )
    |> RowFields.put_default_if_present(
      "thermal_source",
      row["#{side}_thermal_source"]
    )
    |> RowFields.put_default_if_present(
      "thermal_confidence",
      row["#{side}_thermal_confidence"]
    )
  end

  defp threshold_keys("thermal_margin_c"),
    do: ["thermal_margin_c_threshold", "thermal_margin_threshold"]

  defp threshold_keys(field), do: ["#{field}_threshold"]

  def timeline_diff_changed_resource_margin_pressure_row?(row, policy) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_resource_margin_events(row, "timeline_diff", policy) != []
  end

  def timeline_diff_changed_resource_margin_events(row, source_path, policy) do
    evidence = evidence(row)
    spacecraft_id = spacecraft_id(row, evidence)

    ["fuel_margin", "power_margin", "storage_margin", "downlink_margin", "thermal_margin_c"]
    |> Enum.flat_map(fn field ->
      value = ScalarValues.numeric_or_nil(evidence[field])

      threshold =
        threshold(evidence, policy, field)

      if is_number(value) and is_number(threshold) and value <= threshold do
        [
          timeline_diff_changed_resource_margin_event(
            row,
            source_path,
            evidence,
            spacecraft_id,
            field,
            value,
            threshold
          )
        ]
      else
        []
      end
    end)
  end

  defp timeline_diff_changed_resource_margin_event(
         row,
         source_path,
         evidence,
         spacecraft_id,
         field,
         value,
         threshold
       ) do
    %{
      "type" => "resource_margin_pressure",
      "scenario_id" => row["scenario_id"],
      "spacecraft_id" => spacecraft_id,
      "resource_field" => field,
      field => value * 1.0,
      "#{field}_threshold" => threshold,
      "temperature_c" => evidence["temperature_c"],
      "actual_temperature_c" => evidence["actual_temperature_c"],
      "measured_temperature_c" => evidence["measured_temperature_c"],
      "planned_temperature_c" => evidence["planned_temperature_c"],
      "min_operating_temperature_c" => evidence["min_operating_temperature_c"],
      "max_operating_temperature_c" => evidence["max_operating_temperature_c"],
      "thermal_status" => evidence["thermal_status"],
      "thermal_model" => evidence["thermal_model"],
      "thermal_source" => evidence["thermal_source"],
      "thermal_confidence" => evidence["thermal_confidence"],
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_resource_margin",
        "#{field}_timeline_diff_low"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => spacecraft_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  def timeline_diff_changed_resource_availability_pressure_row?(row) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_resource_availability_events(row, "timeline_diff") != []
  end

  def timeline_diff_changed_resource_availability_events(row, source_path) do
    evidence = availability_evidence(row)
    spacecraft_id = spacecraft_id(row, evidence)

    ["spacecraft_available", "payload_available", "antenna_available"]
    |> Enum.filter(&(Map.get(evidence, &1) == false))
    |> Enum.map(fn field ->
      timeline_diff_changed_resource_availability_event(
        row,
        source_path,
        evidence,
        spacecraft_id,
        field
      )
    end)
  end

  defp timeline_diff_changed_resource_availability_event(
         row,
         source_path,
         evidence,
         spacecraft_id,
         field
       ) do
    %{
      "type" => "resource_availability_constraint",
      "scenario_id" => row["scenario_id"],
      "spacecraft_id" => spacecraft_id,
      "resource_field" => field,
      field => false,
      "available" => false,
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "degraded" => evidence["degraded"],
      "mode" => evidence["mode"],
      "incompatible_activity_types" =>
        evidence["incompatible_activity_types"] || evidence["suppressed_activity_types"],
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_resource_availability",
        "#{field}_timeline_diff_false"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => spacecraft_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  defp availability_evidence(row) do
    [
      side_evidence(row, "source"),
      row,
      side_evidence(row, "replacement")
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      evidence =
        evidence
        |> Encoding.stringify_keys()
        |> FeedbackNormalization.normalize_resource_availability_aliases()
        |> Encoding.compact_map()

      Map.merge(merged, evidence)
    end)
  end

  defp side_evidence(row, side) do
    context = Encoding.stringify_keys(row["#{side}_activity_context"] || %{})

    context
    |> RowFields.put_default_if_present(
      "spacecraft_id",
      row["#{side}_spacecraft_id"]
    )
    |> RowFields.put_default_if_present(
      "spacecraft_available",
      row["#{side}_spacecraft_available"]
    )
    |> RowFields.put_default_if_present(
      "spacecraft_available?",
      row["#{side}_spacecraft_available?"]
    )
    |> RowFields.put_default_if_present(
      "spacecraft_availability",
      row["#{side}_spacecraft_availability"]
    )
    |> RowFields.put_default_if_present(
      "payload_available",
      row["#{side}_payload_available"]
    )
    |> RowFields.put_default_if_present(
      "payload_available?",
      row["#{side}_payload_available?"]
    )
    |> RowFields.put_default_if_present(
      "payload_status",
      row["#{side}_payload_status"]
    )
    |> RowFields.put_default_if_present(
      "antenna_available",
      row["#{side}_antenna_available"]
    )
    |> RowFields.put_default_if_present(
      "antenna_available?",
      row["#{side}_antenna_available?"]
    )
    |> RowFields.put_default_if_present(
      "antenna_status",
      row["#{side}_antenna_status"]
    )
    |> RowFields.put_default_if_present("degraded", row["#{side}_degraded"])
    |> RowFields.put_default_if_present("degraded?", row["#{side}_degraded?"])
    |> RowFields.put_default_if_present("mode", row["#{side}_mode"])
    |> RowFields.put_default_if_present(
      "incompatible_activity_types",
      row["#{side}_incompatible_activity_types"]
    )
    |> RowFields.put_default_if_present(
      "suppressed_activity_types",
      row["#{side}_suppressed_activity_types"]
    )
  end

  def timeline_diff_changed_resource_identity_pressure_row?(row) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_resource_identity_mismatch?(row) and
      timeline_diff_changed_resource_identity_field(row) not in [nil, ""]
  end

  def timeline_diff_changed_resource_identity_events(row, source_path) do
    if timeline_diff_changed_resource_identity_pressure_row?(row) do
      [timeline_diff_changed_resource_identity_event(row, source_path)]
    else
      []
    end
  end

  defp timeline_diff_changed_resource_identity_event(row, source_path) do
    field = timeline_diff_changed_resource_identity_field(row)
    spacecraft_id = timeline_diff_changed_resource_identity_spacecraft_id(row)
    planned_resource_id = timeline_diff_changed_planned_resource_id(row)
    realized_resource_id = timeline_diff_changed_realized_resource_id(row)

    %{
      "type" => "resource_availability_constraint",
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "spacecraft_id" => spacecraft_id,
      "resource_field" => field,
      field => false,
      "available" => false,
      "resource_id" => planned_resource_id || realized_resource_id,
      "planned_resource_id" => planned_resource_id,
      "realized_resource_id" => realized_resource_id,
      "resource_match_status" => "mismatch",
      "resource_identity_mismatch_fields" => ["resource"],
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_resource_identity",
        "resource_mismatch",
        "#{field}_timeline_diff_resource_mismatch"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => spacecraft_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  defp timeline_diff_changed_resource_identity_mismatch?(row) do
    case timeline_diff_changed_resource_identity_match_status(row) do
      "mismatch" -> true
      _status -> false
    end
  end

  defp timeline_diff_changed_resource_identity_match_status(row) do
    explicit =
      TimelineDiffFields.first_string(row, [
        "resource_match_status",
        "source_resource_match_status",
        "replacement_resource_match_status",
        ["source_activity_context", "resource_match_status"],
        ["replacement_activity_context", "resource_match_status"]
      ])
      |> ScalarValues.normalized_status_token()

    if explicit in ["matched", "mismatch", "planned_only", "realized_only"] do
      explicit
    else
      TimelineDiffFields.match_status(
        timeline_diff_changed_planned_resource_id(row),
        timeline_diff_changed_realized_resource_id(row)
      )
    end
  end

  defp timeline_diff_changed_planned_resource_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "planned_resource_id",
      "source_planned_resource_id",
      "source_resource_id",
      ["source_activity_context", "planned_resource_id"],
      ["source_activity_context", "resource_id"],
      ["source_activity_context", "resource", "resource_id"],
      ["source_activity_context", "resource", "id"]
    ])
  end

  defp timeline_diff_changed_realized_resource_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "realized_resource_id",
      "replacement_realized_resource_id",
      "replacement_resource_id",
      ["replacement_activity_context", "realized_resource_id"],
      ["replacement_activity_context", "resource_id"],
      ["replacement_activity_context", "resource", "resource_id"],
      ["replacement_activity_context", "resource", "id"]
    ])
  end

  defp timeline_diff_changed_resource_identity_field(row) do
    cond do
      TimelineDiffObservationFeedbackEvents.observation?(row) ->
        "payload_available"

      TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
        TimelineDiffContactFeedbackEvents.contact?(row) or
          TimelineDiffCommandFeedbackEvents.command?(row) ->
        "antenna_available"

      TimelineDiffManeuverFeedbackEvents.maneuver?(row) ->
        "spacecraft_available"

      true ->
        nil
    end
  end

  defp timeline_diff_changed_resource_identity_spacecraft_id(row) do
    [
      row["spacecraft_id"],
      row["scenario_id"],
      get_in(row, ["source_activity_context", "spacecraft_id"]),
      get_in(row, ["source_activity_context", "scenario_id"]),
      get_in(row, ["replacement_activity_context", "spacecraft_id"]),
      get_in(row, ["replacement_activity_context", "scenario_id"])
    ]
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.find(&(is_binary(&1) and &1 != ""))
  end

  defp threshold(row, policy) do
    [
      row["station_throughput_feedback_threshold"],
      row["replacement_station_throughput_feedback_threshold"],
      get_in(row, ["replacement_activity_context", "station_throughput_feedback_threshold"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "station_throughput_feedback_threshold"
      ]),
      row["source_station_throughput_feedback_threshold"],
      get_in(row, ["source_activity_context", "station_throughput_feedback_threshold"]),
      get_in(row, [
        "source_activity_context",
        "throughput_model",
        "station_throughput_feedback_threshold"
      ])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        value

      _value ->
        StrategyPolicyNormalization.numeric_value(
          policy,
          "station_throughput_feedback_threshold",
          0.8
        )
    end
  end

  defp factor(row) do
    [
      row["station_throughput_factor"],
      row["replacement_station_throughput_factor"],
      get_in(row, ["replacement_activity_context", "station_throughput_factor"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "station_throughput_factor"
      ]),
      row["source_station_throughput_factor"],
      get_in(row, ["source_activity_context", "station_throughput_factor"]),
      get_in(row, ["source_activity_context", "throughput_model", "station_throughput_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        actual = actual_mb(row)
        expected = expected_mb(row)

        if is_number(actual) and is_number(expected) and expected > 0.0 do
          actual
          |> Kernel./(expected)
          |> FeedbackNumericValues.clamp_unit_interval()
        end
    end
  end

  defp actual_mb(row) do
    case explicit_actual_mb(row) do
      value when is_number(value) ->
        value

      _value ->
        row
        |> throughput_amount_evidence()
        |> ContactThroughputFields.actual_data_rate_contact_throughput_mb()
    end
  end

  defp expected_mb(row) do
    case explicit_expected_mb(row) do
      value when is_number(value) ->
        value

      _value ->
        row
        |> throughput_amount_evidence()
        |> ContactThroughputFields.expected_contact_throughput_mb()
    end
  end

  defp throughput_amount_evidence(row) do
    [
      row["source_activity_context"],
      row,
      row["replacement_activity_context"]
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      Map.merge(merged, Encoding.stringify_keys(evidence || %{}))
    end)
  end

  defp explicit_actual_mb(row) do
    [
      row["actual_throughput_mb"],
      row["replacement_actual_throughput_mb"],
      get_in(row, ["replacement_activity_context", "actual_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "actual_throughput_mb"]),
      row["source_actual_throughput_mb"],
      get_in(row, ["source_activity_context", "actual_throughput_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "actual_throughput_mb"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp explicit_expected_mb(row) do
    [
      row["expected_throughput_mb"],
      row["estimated_throughput_mb"],
      row["planned_throughput_mb"],
      row["planned_estimated_throughput_mb"],
      row["estimated_downlink_mb"],
      row["planned_downlink_mb"],
      row["required_downlink_mb"],
      row["required_data_volume_mb"],
      row["replacement_expected_throughput_mb"],
      row["replacement_estimated_throughput_mb"],
      row["replacement_planned_throughput_mb"],
      row["replacement_planned_estimated_throughput_mb"],
      row["replacement_estimated_downlink_mb"],
      row["replacement_planned_downlink_mb"],
      row["replacement_required_downlink_mb"],
      row["replacement_required_data_volume_mb"],
      get_in(row, ["replacement_activity_context", "expected_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "estimated_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "planned_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "planned_estimated_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "estimated_downlink_mb"]),
      get_in(row, ["replacement_activity_context", "planned_downlink_mb"]),
      get_in(row, ["replacement_activity_context", "required_downlink_mb"]),
      get_in(row, ["replacement_activity_context", "required_data_volume_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "expected_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "estimated_throughput_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "planned_throughput_mb"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "planned_estimated_throughput_mb"
      ]),
      get_in(row, ["replacement_activity_context", "throughput_model", "estimated_downlink_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "planned_downlink_mb"]),
      get_in(row, ["replacement_activity_context", "throughput_model", "required_downlink_mb"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "required_data_volume_mb"
      ]),
      row["source_expected_throughput_mb"],
      row["source_estimated_throughput_mb"],
      row["source_planned_throughput_mb"],
      row["source_planned_estimated_throughput_mb"],
      row["source_estimated_downlink_mb"],
      row["source_planned_downlink_mb"],
      row["source_required_downlink_mb"],
      row["source_required_data_volume_mb"],
      get_in(row, ["source_activity_context", "expected_throughput_mb"]),
      get_in(row, ["source_activity_context", "estimated_throughput_mb"]),
      get_in(row, ["source_activity_context", "planned_throughput_mb"]),
      get_in(row, ["source_activity_context", "planned_estimated_throughput_mb"]),
      get_in(row, ["source_activity_context", "estimated_downlink_mb"]),
      get_in(row, ["source_activity_context", "planned_downlink_mb"]),
      get_in(row, ["source_activity_context", "required_downlink_mb"]),
      get_in(row, ["source_activity_context", "required_data_volume_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "expected_throughput_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "estimated_throughput_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "planned_throughput_mb"]),
      get_in(row, [
        "source_activity_context",
        "throughput_model",
        "planned_estimated_throughput_mb"
      ]),
      get_in(row, ["source_activity_context", "throughput_model", "estimated_downlink_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "planned_downlink_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "required_downlink_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "required_data_volume_mb"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def timeline_diff_changed_station_throughput_pressure_row?(row, policy) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      timeline_diff_changed_station_throughput_events(row, "timeline_diff", policy) !=
        []
  end

  def timeline_diff_changed_station_throughput_events(row, source_path, policy) do
    factor = factor(row)
    threshold = threshold(row, policy)

    if FeedbackNumericValues.low_feedback_factor?(factor, threshold) do
      [timeline_diff_changed_station_throughput_event(row, source_path, factor)]
    else
      []
    end
  end

  defp timeline_diff_changed_station_throughput_event(row, source_path, factor) do
    %{
      "type" => "station_throughput_feedback",
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" => TimelineDiffFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "station_throughput_factor" => factor,
      "actual_throughput_mb" => actual_mb(row),
      "estimated_throughput_mb" => expected_mb(row),
      "expected_throughput_mb" => expected_mb(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_station_throughput"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
