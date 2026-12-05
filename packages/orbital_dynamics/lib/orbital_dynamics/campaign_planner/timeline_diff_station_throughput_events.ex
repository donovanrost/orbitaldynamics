defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputFields

  def timeline_diff_changed_station_throughput_pressure_row?(row, policy) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      timeline_diff_changed_station_throughput_events(row, "timeline_diff", policy) !=
        []
  end

  def timeline_diff_changed_station_throughput_events(row, source_path, policy) do
    factor = TimelineDiffStationThroughputFields.factor(row)
    threshold = TimelineDiffStationThroughputFields.threshold(row, policy)

    if FeedbackNumericValues.low_feedback_factor?(factor, threshold) do
      [timeline_diff_changed_station_throughput_event(row, source_path, factor)]
    else
      []
    end
  end

  defp timeline_diff_changed_station_throughput_event(row, source_path, factor) do
    %{
      "type" => "station_throughput_feedback",
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "ground_station_id" => TimelineDiffActivityFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "station_throughput_factor" => factor,
      "actual_throughput_mb" => TimelineDiffStationThroughputFields.actual_mb(row),
      "estimated_throughput_mb" => TimelineDiffStationThroughputFields.expected_mb(row),
      "expected_throughput_mb" => TimelineDiffStationThroughputFields.expected_mb(row),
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
        "timeline_diff_changed_station_throughput"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffActivityFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
