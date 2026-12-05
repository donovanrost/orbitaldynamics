defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingFields

  def timeline_diff_changed_observation_lighting_gap?(row) do
    target_id = TimelineDiffObservationFeedbackEvents.target_id(row)

    ScalarValues.stable_id_string?(target_id) and
      TimelineDiffObservationLightingFields.observation_lighting_factor(row) < 1.0 and
      TimelineDiffObservationLightingFields.observation_lighting_evidence?(row)
  end

  def timeline_diff_changed_observation_lighting_event(row, source_path) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "observation_success_factor" =>
        TimelineDiffObservationLightingFields.observation_lighting_factor(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffStatusTransitionFields.status_transition(row),
      "transition_type" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_type"),
      "transition_category" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffStatusTransitionFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffStatusTransitionFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" =>
        TimelineDiffObservationLightingFields.observation_lighting_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> put_optional_string(
      "lighting_condition_match_status",
      TimelineDiffObservationLightingFields.lighting_condition_match_status(row)
    )
    |> put_optional_string(
      "planned_lighting_condition",
      TimelineDiffObservationLightingFields.planned_lighting_condition(row)
    )
    |> put_optional_string(
      "realized_lighting_condition",
      TimelineDiffObservationLightingFields.realized_lighting_condition(row)
    )
    |> put_optional_string(
      "lighting_condition_detail",
      TimelineDiffObservationLightingFields.lighting_condition_detail(row)
    )
    |> put_optional_string(
      "lighting_condition_model",
      TimelineDiffObservationLightingFields.lighting_condition_model(row)
    )
    |> put_optional_string(
      "lighting_detail_model",
      TimelineDiffObservationLightingFields.lighting_detail_model(row)
    )
    |> put_optional_string(
      "lighting_confidence",
      TimelineDiffObservationLightingFields.lighting_confidence(row)
    )
    |> put_optional_number(
      "eclipse_overlap_fraction",
      TimelineDiffObservationLightingFields.eclipse_overlap_fraction(row)
    )
    |> put_optional_number(
      "eclipse_overlap_s",
      TimelineDiffObservationLightingFields.eclipse_overlap_s(row)
    )
  end

  defp put_optional_number(map, _field, value) when not is_number(value), do: map
  defp put_optional_number(map, field, value), do: Map.put(map, field, value)

  defp put_optional_string(map, _field, value) when value in [nil, ""], do: map
  defp put_optional_string(map, field, value), do: Map.put(map, field, value)
end
