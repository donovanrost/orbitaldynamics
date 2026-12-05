defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationIdentityEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationIdentityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationProductIdentityEvents

  def timeline_diff_changed_observation_target_identity_gap?(row) do
    ScalarValues.stable_id_string?(
      TimelineDiffObservationIdentityFields.planned_observation_target_id(row)
    ) and
      TimelineDiffObservationIdentityFields.explicit_observation_target_match_status(row) ==
        "mismatch"
  end

  def timeline_diff_changed_observation_target_identity_event(row, source_path) do
    planned_target_id =
      TimelineDiffObservationIdentityFields.planned_observation_target_id(row)

    %{
      "type" => "observation_success_feedback",
      "target_id" => planned_target_id,
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "observation_success_factor" => 0.0,
      "target_match_status" =>
        TimelineDiffObservationIdentityFields.observation_target_match_status(row),
      "planned_target_id" => planned_target_id,
      "realized_target_id" =>
        TimelineDiffObservationIdentityFields.realized_observation_target_id(row),
      "observation_result" => TimelineDiffObservationFeedbackEvents.result(row),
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
        "timeline_diff_changed_observation_target_identity",
        "target_mismatch"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => planned_target_id,
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  def timeline_diff_changed_observation_product_identity_gap?(row) do
    TimelineDiffObservationProductIdentityEvents.timeline_diff_changed_observation_product_identity_gap?(
      row
    )
  end

  def timeline_diff_changed_observation_product_identity_event(row, source_path) do
    TimelineDiffObservationProductIdentityEvents.timeline_diff_changed_observation_product_identity_event(
      row,
      source_path
    )
  end
end
