defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.{
    ScalarValues,
    ScoreTermIdentifiers,
    TimelineDiffActivityFields,
    TimelineDiffCollectionLatencyFields,
    TimelineDiffContactFeedbackEvents,
    TimelineDiffDownlinkFeedbackEvents,
    TimelineDiffFieldValues,
    TimelineDiffObservationFeedbackEvents,
    TimelineDiffStatusTransitionFields,
    ValueEncoding
  }

  def timeline_diff_changed_collection_latency_pressure_row?(row) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_collection_latency_events(row, "timeline_diff") != []
  end

  def timeline_diff_changed_collection_latency_events(row, source_path) do
    if TimelineDiffCollectionLatencyFields.gap?(row) and
         TimelineDiffCollectionLatencyFields.routed?(row) do
      [timeline_diff_changed_collection_latency_event(row, source_path)]
    else
      []
    end
  end

  defp timeline_diff_changed_collection_latency_event(row, source_path) do
    evidence = TimelineDiffCollectionLatencyFields.evidence(row)
    max_latency_s = TimelineDiffCollectionLatencyFields.max_s(row)
    planned_latency_s = TimelineDiffCollectionLatencyFields.planned_s(row)
    latency_gap_s = TimelineDiffCollectionLatencyFields.gap_s(row)
    starts_at_s = TimelineDiffCollectionLatencyFields.window_start_s(row)

    ends_at_s =
      TimelineDiffCollectionLatencyFields.deadline_s(row) ||
        if(is_number(starts_at_s) and is_number(max_latency_s), do: starts_at_s + max_latency_s) ||
        TimelineDiffActivityFields.window_end_s(row)

    %{
      "type" => "downlink_completion_gap",
      "objective_id" => TimelineDiffCollectionLatencyFields.objective_id(row),
      "objective_type" => "collection_latency",
      "latency_objective" => true,
      "target_id" =>
        target_id(row) ||
          ScoreTermIdentifiers.primary_target_id(evidence),
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "ground_station_id" =>
        TimelineDiffActivityFields.ground_station_id(row) ||
          ScoreTermIdentifiers.station_id(evidence),
      "collection_id" => ScoreTermIdentifiers.collection_id(evidence),
      "collection_ids" => ScoreTermIdentifiers.collection_ids(evidence),
      "product_id" => ScoreTermIdentifiers.product_id(evidence),
      "product_ids" => ScoreTermIdentifiers.product_ids(evidence),
      "payload_id" => ScoreTermIdentifiers.payload_id(evidence),
      "payload_ids" => ScoreTermIdentifiers.payload_ids(evidence),
      "instrument_id" => ScoreTermIdentifiers.instrument_id(evidence),
      "instrument_ids" => ScoreTermIdentifiers.instrument_ids(evidence),
      "starts_at_s" => starts_at_s,
      "ends_at_s" => ends_at_s,
      "required_contacts" => TimelineDiffActivityFields.required_contacts(row),
      "planned_contacts" => TimelineDiffActivityFields.planned_contacts(row),
      "required_downlink_mb" => required_downlink_mb(row),
      "planned_downlink_mb" => planned_downlink_mb(row),
      "max_latency_s" => max_latency_s,
      "planned_latency_s" => planned_latency_s,
      "latency_gap_s" => latency_gap_s,
      "source_activity_id" => TimelineDiffCollectionLatencyFields.source_activity_id(row),
      "source_activity_ids" => TimelineDiffActivityFields.changed_source_activity_ids(row),
      "missed_downlink_activity_id" =>
        TimelineDiffCollectionLatencyFields.downlink_activity_id(row),
      "missed_downlink_activity_ids" =>
        TimelineDiffCollectionLatencyFields.downlink_activity_ids(row),
      "realized_status" => TimelineDiffStatusTransitionFields.realized_status(row),
      "contact_result" => TimelineDiffContactFeedbackEvents.result(row),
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
      "derivation_reasons" => TimelineDiffCollectionLatencyFields.reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" =>
        TimelineDiffCollectionLatencyFields.source_activity_id(row) ||
          ScoreTermIdentifiers.collection_id(evidence) ||
          target_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  defp target_id(row) do
    TimelineDiffObservationFeedbackEvents.target_id(row)
  end

  defp required_downlink_mb(row) do
    TimelineDiffDownlinkFeedbackEvents.required_mb(row)
  end

  defp planned_downlink_mb(row) do
    TimelineDiffDownlinkFeedbackEvents.planned_mb(row)
  end
end
