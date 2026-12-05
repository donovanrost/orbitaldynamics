defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPriorityEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TargetPriorityFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPriorityFields

  def timeline_diff_changed_observation_target_priority_gap?(row, policy) do
    target_id = TimelineDiffObservationFeedbackEvents.target_id(row)
    priority = TimelineDiffObservationPriorityFields.target_priority(row)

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
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "priority" => TimelineDiffObservationPriorityFields.target_priority(row),
      "latitude_deg" => TimelineDiffObservationPriorityFields.target_number(row, "latitude_deg"),
      "longitude_deg" =>
        TimelineDiffObservationPriorityFields.target_number(row, "longitude_deg"),
      "minimum_elevation_deg" =>
        TimelineDiffObservationPriorityFields.target_number(
          row,
          "minimum_elevation_deg"
        ),
      "target_priority_source" =>
        TimelineDiffObservationPriorityFields.target_priority_source(row),
      "target_priority_objective_ids" =>
        TimelineDiffObservationPriorityFields.target_priority_objective_ids(row),
      "target_priority_objective_type" =>
        TimelineDiffObservationPriorityFields.target_priority_objective_type(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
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
        "timeline_diff_changed_target_priority"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => target_id,
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
