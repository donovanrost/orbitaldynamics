defmodule Orbital.ReplanningEvidence.TimelineDiffContactCommandIdentity do
  @moduledoc """
  Contact and command identity mismatch fields, payloads and pressure events for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.TimelineDiffCommandFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffContact.FeedbackEvents,
    as: TimelineDiffContactFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffDownlinkFeedbackEvents
  alias Orbital.ReplanningEvidence.TimelineDiffFields
  alias Orbital.ReplanningEvidence.TimelineDiffContact.LinkQuality, as: TimelineDiffLinkQuality

  defp contact_identity_reasons(row) do
    [
      "timeline_diff_changed_activity",
      "timeline_diff_changed_contact_identity"
    ] ++ Enum.map(contact_identity_mismatch_fields(row), &"#{&1}_mismatch")
  end

  defp contact_identity_mismatch?(row) do
    contact_identity_mismatch_fields(row) != []
  end

  defp contact_identity_mismatch_fields(row) do
    ["direction", "ground_station", "source_window"]
    |> Enum.filter(&(contact_identity_match_status(row, &1) == "mismatch"))
  end

  defp contact_identity_match_status(row, "direction") do
    TimelineDiffFields.match_status(
      planned_contact_direction(row),
      realized_contact_direction(row)
    )
  end

  defp contact_identity_match_status(row, "ground_station") do
    TimelineDiffFields.match_status(
      planned_ground_station_id(row),
      realized_ground_station_id(row)
    )
  end

  defp contact_identity_match_status(row, "source_window") do
    TimelineDiffFields.match_status(
      planned_source_window_id(row),
      realized_source_window_id(row)
    )
  end

  defp command_identity_reasons(row) do
    [
      "timeline_diff_changed_activity",
      "timeline_diff_changed_command_identity"
    ] ++ Enum.map(command_identity_mismatch_fields(row), &"#{&1}_mismatch")
  end

  defp command_identity_mismatch?(row) do
    command_identity_mismatch_fields(row) != []
  end

  defp command_identity_mismatch_fields(row) do
    ["direction", "ground_station", "source_window"]
    |> Enum.filter(&(command_identity_match_status(row, &1) == "mismatch"))
  end

  defp command_identity_match_status(row, field) do
    contact_identity_match_status(row, field)
  end

  defp contact_direction(row) do
    realized_contact_direction(row) || planned_contact_direction(row)
  end

  defp planned_contact_direction(row) do
    TimelineDiffFields.first_string(row, [
      "planned_direction",
      "source_planned_direction",
      "source_direction",
      ["source_activity_context", "planned_direction"],
      ["source_activity_context", "direction"]
    ])
    |> ScalarValues.normalized_status_token()
  end

  defp realized_contact_direction(row) do
    TimelineDiffFields.first_string(row, [
      "realized_direction",
      "replacement_realized_direction",
      "replacement_direction",
      ["replacement_activity_context", "realized_direction"],
      ["replacement_activity_context", "direction"]
    ])
    |> ScalarValues.normalized_status_token()
  end

  defp planned_ground_station_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "planned_ground_station_id",
      "source_planned_ground_station_id",
      "source_ground_station_id",
      "source_station_id",
      ["source_activity_context", "planned_ground_station_id"],
      ["source_activity_context", "ground_station_id"],
      ["source_activity_context", "station_id"],
      ["source_activity_context", "ground_station", "ground_station_id"],
      ["source_activity_context", "ground_station", "station_id"],
      ["source_activity_context", "ground_station", "id"],
      ["source_activity_context", "station", "ground_station_id"],
      ["source_activity_context", "station", "station_id"],
      ["source_activity_context", "station", "id"]
    ])
  end

  defp realized_ground_station_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "realized_ground_station_id",
      "replacement_realized_ground_station_id",
      "replacement_ground_station_id",
      "replacement_station_id",
      ["replacement_activity_context", "realized_ground_station_id"],
      ["replacement_activity_context", "ground_station_id"],
      ["replacement_activity_context", "station_id"],
      ["replacement_activity_context", "ground_station", "ground_station_id"],
      ["replacement_activity_context", "ground_station", "station_id"],
      ["replacement_activity_context", "ground_station", "id"],
      ["replacement_activity_context", "station", "ground_station_id"],
      ["replacement_activity_context", "station", "station_id"],
      ["replacement_activity_context", "station", "id"]
    ])
  end

  defp contact_source_window_id(row) do
    realized_source_window_id(row) || planned_source_window_id(row)
  end

  defp planned_source_window_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "planned_source_window_id",
      "source_planned_source_window_id",
      "source_source_window_id",
      "source_window_id",
      ["source_activity_context", "planned_source_window_id"],
      ["source_activity_context", "source_window_id"],
      ["source_activity_context", "source_window", "source_window_id"],
      ["source_activity_context", "source_window", "id"]
    ])
  end

  defp realized_source_window_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "realized_source_window_id",
      "replacement_realized_source_window_id",
      "replacement_source_window_id",
      ["replacement_activity_context", "realized_source_window_id"],
      ["replacement_activity_context", "source_window_id"],
      ["replacement_activity_context", "source_window", "source_window_id"],
      ["replacement_activity_context", "source_window", "id"]
    ])
  end

  def timeline_diff_changed_contact_identity_pressure_row?(row) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      contact_identity_mismatch?(row) and
      not TimelineDiffContactFeedbackEvents.gap?(row) and
      not TimelineDiffLinkQuality.link_quality_gap?(row)
  end

  def timeline_diff_changed_contact_identity_events(row, source_path) do
    if timeline_diff_changed_contact_identity_pressure_row?(row) do
      [contact_identity_payload(row, source_path)]
    else
      []
    end
  end

  defp contact_identity_payload(row, source_path) do
    %{
      "type" => "contact_success_feedback",
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" => TimelineDiffFields.ground_station_id(row),
      "planned_ground_station_id" => planned_ground_station_id(row),
      "realized_ground_station_id" => realized_ground_station_id(row),
      "ground_station_match_status" =>
        contact_identity_match_status(
          row,
          "ground_station"
        ),
      "direction" => contact_direction(row),
      "planned_direction" => planned_contact_direction(row),
      "realized_direction" => realized_contact_direction(row),
      "direction_match_status" =>
        contact_identity_match_status(
          row,
          "direction"
        ),
      "source_window_id" => contact_source_window_id(row),
      "planned_source_window_id" => planned_source_window_id(row),
      "realized_source_window_id" => realized_source_window_id(row),
      "source_window_match_status" =>
        contact_identity_match_status(
          row,
          "source_window"
        ),
      "contact_identity_mismatch_fields" => contact_identity_mismatch_fields(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "contact_success_factor" => 0.0,
      "contact_result" => TimelineDiffContactFeedbackEvents.result(row),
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
      "derivation_reasons" => contact_identity_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  def timeline_diff_changed_command_identity_pressure_row?(row) do
    row["diff_status"] == "changed" and
      TimelineDiffCommandFeedbackEvents.command?(row) and
      command_identity_mismatch?(row) and
      not TimelineDiffCommandFeedbackEvents.gap?(row)
  end

  def timeline_diff_changed_command_identity_events(row, source_path) do
    if timeline_diff_changed_command_identity_pressure_row?(row) do
      [command_identity_payload(row, source_path)]
    else
      []
    end
  end

  defp command_identity_payload(row, source_path) do
    %{
      "type" => "command_success_feedback",
      "activity_id" => row["source_activity_id"] || row["replacement_activity_id"],
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" => TimelineDiffFields.ground_station_id(row),
      "planned_ground_station_id" => planned_ground_station_id(row),
      "realized_ground_station_id" => realized_ground_station_id(row),
      "ground_station_match_status" =>
        command_identity_match_status(
          row,
          "ground_station"
        ),
      "direction" => contact_direction(row),
      "planned_direction" => planned_contact_direction(row),
      "realized_direction" => realized_contact_direction(row),
      "direction_match_status" =>
        command_identity_match_status(
          row,
          "direction"
        ),
      "source_window_id" => contact_source_window_id(row),
      "planned_source_window_id" => planned_source_window_id(row),
      "realized_source_window_id" => realized_source_window_id(row),
      "source_window_match_status" =>
        command_identity_match_status(
          row,
          "source_window"
        ),
      "command_identity_mismatch_fields" => command_identity_mismatch_fields(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "command_success_factor" => 0.0,
      "command_result" => TimelineDiffCommandFeedbackEvents.command_result(row),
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
      "derivation_reasons" => command_identity_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"] || row["replacement_activity_id"],
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
