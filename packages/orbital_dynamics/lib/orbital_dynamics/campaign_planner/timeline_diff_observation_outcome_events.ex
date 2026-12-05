defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationOutcomeEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.ProviderResultValues
  alias OrbitalDynamics.CampaignPlanner.RealizedActivitySuccessValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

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
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "required_observations" => 1,
      "planned_observations" => 0,
      "observation_success_factor" => timeline_diff_changed_observation_success_factor(row),
      "observation_result" => timeline_diff_changed_observation_result(row),
      "realized_status" => TimelineDiffStatusTransitionFields.realized_status(row),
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
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_observation"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  def timeline_diff_changed_observation_success_factor(row) do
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
        |> TimelineDiffActivityFields.replacement_evidence()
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
