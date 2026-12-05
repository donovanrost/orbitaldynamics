defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffCommandIdentityEventPayload do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentityFields

  def build(row, source_path) do
    %{
      "type" => "command_success_feedback",
      "activity_id" => row["source_activity_id"] || row["replacement_activity_id"],
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "ground_station_id" => TimelineDiffActivityFields.ground_station_id(row),
      "planned_ground_station_id" =>
        TimelineDiffContactCommandIdentityFields.planned_ground_station_id(row),
      "realized_ground_station_id" =>
        TimelineDiffContactCommandIdentityFields.realized_ground_station_id(row),
      "ground_station_match_status" =>
        TimelineDiffContactCommandIdentityFields.command_identity_match_status(
          row,
          "ground_station"
        ),
      "direction" => TimelineDiffContactCommandIdentityFields.contact_direction(row),
      "planned_direction" =>
        TimelineDiffContactCommandIdentityFields.planned_contact_direction(row),
      "realized_direction" =>
        TimelineDiffContactCommandIdentityFields.realized_contact_direction(row),
      "direction_match_status" =>
        TimelineDiffContactCommandIdentityFields.command_identity_match_status(
          row,
          "direction"
        ),
      "source_window_id" =>
        TimelineDiffContactCommandIdentityFields.contact_source_window_id(row),
      "planned_source_window_id" =>
        TimelineDiffContactCommandIdentityFields.planned_source_window_id(row),
      "realized_source_window_id" =>
        TimelineDiffContactCommandIdentityFields.realized_source_window_id(row),
      "source_window_match_status" =>
        TimelineDiffContactCommandIdentityFields.command_identity_match_status(
          row,
          "source_window"
        ),
      "command_identity_mismatch_fields" =>
        TimelineDiffContactCommandIdentityFields.command_identity_mismatch_fields(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "command_success_factor" => 0.0,
      "command_result" => TimelineDiffCommandFeedbackEvents.command_result(row),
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
      "derivation_reasons" =>
        TimelineDiffContactCommandIdentityFields.command_identity_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"] || row["replacement_activity_id"],
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
