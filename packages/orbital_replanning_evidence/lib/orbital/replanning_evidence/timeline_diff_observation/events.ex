defmodule Orbital.ReplanningEvidence.TimelineDiffObservation.Events do
  @moduledoc """
  Observation lighting, pointing, priority, quality and outcome pressure events for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.FeedbackNumericValues
  alias Orbital.ReplanningEvidence.ObservationFeedbackEvents
  alias Orbital.CampaignEvidence.ProviderResultValues
  alias Orbital.ReplanningEvidence.RealizedActivitySuccessValues
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.TargetPriorityFeedbackEvents
  alias Orbital.ReplanningEvidence.TimelineDiffFields

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.FeedbackEvents,
    as: TimelineDiffObservationFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.Fields,
    as: TimelineDiffObservationFields

  def timeline_diff_changed_observation_lighting_gap?(row) do
    target_id = TimelineDiffObservationFeedbackEvents.target_id(row)

    ScalarValues.stable_id_string?(target_id) and
      TimelineDiffObservationFields.observation_lighting_factor(row) < 1.0 and
      TimelineDiffObservationFields.observation_lighting_evidence?(row)
  end

  def timeline_diff_changed_observation_lighting_event(row, source_path) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffFields.window_end_s(row),
      "observation_success_factor" =>
        TimelineDiffObservationFields.observation_lighting_factor(row),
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
      "derivation_reasons" => TimelineDiffObservationFields.observation_lighting_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Map.put(
      "lighting_condition_match_status",
      TimelineDiffObservationFields.lighting_condition_match_status(row)
    )
    |> Map.put(
      "planned_lighting_condition",
      TimelineDiffObservationFields.planned_lighting_condition(row)
    )
    |> Map.put(
      "realized_lighting_condition",
      TimelineDiffObservationFields.realized_lighting_condition(row)
    )
    |> Map.put(
      "lighting_condition_detail",
      TimelineDiffObservationFields.lighting_condition_detail(row)
    )
    |> Map.put(
      "lighting_condition_model",
      TimelineDiffObservationFields.lighting_condition_model(row)
    )
    |> Map.put(
      "lighting_detail_model",
      TimelineDiffObservationFields.lighting_detail_model(row)
    )
    |> Map.put(
      "lighting_confidence",
      TimelineDiffObservationFields.lighting_confidence(row)
    )
    |> Map.put(
      "eclipse_overlap_fraction",
      TimelineDiffObservationFields.eclipse_overlap_fraction(row)
    )
    |> Map.put(
      "eclipse_overlap_s",
      TimelineDiffObservationFields.eclipse_overlap_s(row)
    )
  end

  def timeline_diff_changed_observation_pointing_gap?(row) do
    target_id = TimelineDiffObservationFields.feedback_target_id(row)

    ScalarValues.stable_id_string?(target_id) and
      TimelineDiffObservationFields.pointing_assessment_factor(row) < 1.0
  end

  def timeline_diff_changed_observation_pointing_event(row, source_path) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => TimelineDiffObservationFields.feedback_target_id(row),
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffFields.window_end_s(row),
      "observation_success_factor" =>
        TimelineDiffObservationFields.pointing_assessment_factor(row),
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
      "derivation_reasons" => TimelineDiffObservationFields.reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFields.feedback_target_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Map.put(
      "pointing_target_match_status",
      TimelineDiffObservationFields.match_status(
        row,
        "pointing_target_match_status"
      )
    )
    |> Map.put(
      "pointing_mode_match_status",
      TimelineDiffObservationFields.match_status(
        row,
        "pointing_mode_match_status"
      )
    )
    |> Map.put(
      "planned_pointing_target_id",
      TimelineDiffObservationFields.planned_pointing_target_id(row)
    )
    |> Map.put(
      "realized_pointing_target_id",
      TimelineDiffObservationFields.realized_pointing_target_id(row)
    )
    |> Map.put(
      "planned_pointing_mode",
      TimelineDiffObservationFields.planned_pointing_mode(row)
    )
    |> Map.put(
      "realized_pointing_mode",
      TimelineDiffObservationFields.realized_pointing_mode(row)
    )
    |> Map.put(
      "pointing_status",
      TimelineDiffObservationFields.pointing_status(row)
    )
    |> Map.put(
      "pointing_error_deg",
      TimelineDiffObservationFields.pointing_error_deg(row)
    )
    |> Map.put(
      "pointing_model",
      TimelineDiffObservationFields.pointing_model(row)
    )
    |> Map.put(
      "pointing_source",
      TimelineDiffObservationFields.pointing_source(row)
    )
    |> Map.put(
      "attitude_target_match_status",
      TimelineDiffObservationFields.match_status(
        row,
        "attitude_target_match_status"
      )
    )
    |> Map.put(
      "attitude_mode_match_status",
      TimelineDiffObservationFields.match_status(
        row,
        "attitude_mode_match_status"
      )
    )
    |> Map.put(
      "planned_attitude_target_id",
      TimelineDiffObservationFields.planned_attitude_target_id(row)
    )
    |> Map.put(
      "realized_attitude_target_id",
      TimelineDiffObservationFields.realized_attitude_target_id(row)
    )
    |> Map.put(
      "planned_attitude_mode",
      TimelineDiffObservationFields.planned_attitude_mode(row)
    )
    |> Map.put(
      "realized_attitude_mode",
      TimelineDiffObservationFields.realized_attitude_mode(row)
    )
    |> Map.put(
      "attitude_status",
      TimelineDiffObservationFields.attitude_status(row)
    )
    |> Map.put(
      "attitude_error_deg",
      TimelineDiffObservationFields.attitude_error_deg(row)
    )
    |> Map.put(
      "attitude_model",
      TimelineDiffObservationFields.attitude_model(row)
    )
    |> Map.put(
      "attitude_source",
      TimelineDiffObservationFields.attitude_source(row)
    )
  end

  def timeline_diff_changed_observation_target_priority_gap?(row, policy) do
    target_id = TimelineDiffObservationFeedbackEvents.target_id(row)
    priority = TimelineDiffObservationFields.target_priority(row)

    threshold =
      ScalarValues.numeric_or_nil(policy["target_priority_feedback_threshold"])

    ScalarValues.stable_id_string?(target_id) and
      TargetPriorityFeedbackEvents.high_priority?(priority, threshold)
  end

  def timeline_diff_changed_observation_target_priority_event(row, source_path) do
    target_id = TimelineDiffObservationFeedbackEvents.target_id(row)

    %{
      "type" => "target_priority_feedback",
      "target_id" => target_id,
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "priority" => TimelineDiffObservationFields.target_priority(row),
      "latitude_deg" => TimelineDiffObservationFields.target_number(row, "latitude_deg"),
      "longitude_deg" => TimelineDiffObservationFields.target_number(row, "longitude_deg"),
      "minimum_elevation_deg" =>
        TimelineDiffObservationFields.target_number(
          row,
          "minimum_elevation_deg"
        ),
      "target_priority_source" => TimelineDiffObservationFields.target_priority_source(row),
      "target_priority_objective_ids" =>
        TimelineDiffObservationFields.target_priority_objective_ids(row),
      "target_priority_objective_type" =>
        TimelineDiffObservationFields.target_priority_objective_type(row),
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
        "timeline_diff_changed_target_priority"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => target_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  def timeline_diff_changed_observation_quality_gap?(row) do
    score = TimelineDiffObservationFields.image_quality_score(row)
    status = TimelineDiffObservationFields.image_quality_status(row)

    cloud_cover_fraction =
      TimelineDiffObservationFields.cloud_cover_fraction(row)

    blur_score = TimelineDiffObservationFields.blur_score(row)

    {factor, _source} =
      ObservationFeedbackEvents.quality_factor(
        score,
        status,
        cloud_cover_fraction,
        blur_score
      )

    TimelineDiffObservationFeedbackEvents.target_id(row) not in [nil, ""] and
      factor < 1.0 and
      (is_number(score) or is_number(cloud_cover_fraction) or is_number(blur_score) or
         status not in [nil, ""])
  end

  def build(row, source_path) do
    score = TimelineDiffObservationFields.image_quality_score(row)
    status = TimelineDiffObservationFields.image_quality_status(row)

    cloud_cover_fraction =
      TimelineDiffObservationFields.cloud_cover_fraction(row)

    blur_score = TimelineDiffObservationFields.blur_score(row)

    {factor, factor_source} =
      ObservationFeedbackEvents.quality_factor(
        score,
        status,
        cloud_cover_fraction,
        blur_score
      )

    %{
      "type" => "observation_success_feedback",
      "target_id" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffFields.window_end_s(row),
      "observation_success_factor" => factor,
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
        "timeline_diff_changed_observation_quality"
      ],
      "quality_factor_source" => factor_source,
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Map.put("image_quality_score", score)
    |> Map.put("image_quality_status", status)
    |> Map.put(
      "image_quality_source",
      TimelineDiffObservationFields.image_quality_source(row)
    )
    |> Map.put("cloud_cover_fraction", cloud_cover_fraction)
    |> Map.put("blur_score", blur_score)
  end

  def timeline_diff_changed_observation_gap?(row) do
    case timeline_diff_changed_observation_success_factor(row) do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  def timeline_diff_changed_observation_event(row, source_path) do
    %{
      "type" => "urgent_target",
      "objective_type" => "target_revisit",
      "target_id" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "required_observations" => 1,
      "planned_observations" => 0,
      "observation_success_factor" => timeline_diff_changed_observation_success_factor(row),
      "observation_result" => timeline_diff_changed_observation_result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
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
        "timeline_diff_changed_observation"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
  end

  defp timeline_diff_changed_observation_success_factor(row) do
    [
      row["observation_success_factor"],
      row["replacement_observation_success_factor"],
      get_in(row, ["replacement_activity_context", "observation_success_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        row
        |> TimelineDiffFields.replacement_evidence()
        |> RealizedActivitySuccessValues.observation()
    end
  end

  def timeline_diff_changed_observation_result(row) do
    [
      row["replacement_observation_result"],
      get_in(row, ["replacement_activity_context", "observation_result"]),
      row["observation_result"],
      row["source_observation_result"],
      get_in(row, ["source_activity_context", "observation_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end
end
