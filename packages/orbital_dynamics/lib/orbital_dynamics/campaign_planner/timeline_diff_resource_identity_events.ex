defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffResourceIdentityEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffManeuverFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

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
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "spacecraft_id" => spacecraft_id,
      "resource_field" => field,
      field => false,
      "available" => false,
      "resource_id" => planned_resource_id || realized_resource_id,
      "planned_resource_id" => planned_resource_id,
      "realized_resource_id" => realized_resource_id,
      "resource_match_status" => "mismatch",
      "resource_identity_mismatch_fields" => ["resource"],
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
        "timeline_diff_changed_resource_identity",
        "resource_mismatch",
        "#{field}_timeline_diff_resource_mismatch"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => spacecraft_id,
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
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
      TimelineDiffFieldValues.first_string(row, [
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
      TimelineDiffFieldValues.match_status(
        timeline_diff_changed_planned_resource_id(row),
        timeline_diff_changed_realized_resource_id(row)
      )
    end
  end

  defp timeline_diff_changed_planned_resource_id(row) do
    TimelineDiffFieldValues.first_stable_id(row, [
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
    TimelineDiffFieldValues.first_stable_id(row, [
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
end
