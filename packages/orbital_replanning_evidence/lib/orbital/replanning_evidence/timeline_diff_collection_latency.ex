defmodule Orbital.ReplanningEvidence.TimelineDiffCollectionLatency do
  @moduledoc """
  Collection-latency fields and pressure events for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  alias Orbital.ReplanningEvidence.ScoreTermPressureBranches

  alias Orbital.ReplanningEvidence.TimelineDiffContact.FeedbackEvents,
    as: TimelineDiffContactFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffDownlinkFeedbackEvents
  alias Orbital.ReplanningEvidence.TimelineDiffFields

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.FeedbackEvents,
    as: TimelineDiffObservationFeedbackEvents

  defp routed?(row) do
    evidence = evidence(row)

    [
      source_activity_id(row),
      TimelineDiffObservationFeedbackEvents.target_id(row),
      ScoreTermPressureBranches.primary_target_id(evidence),
      TimelineDiffFields.ground_station_id(row),
      ScoreTermIdentifiers.station_id(evidence),
      ScoreTermIdentifiers.collection_id(evidence),
      ScoreTermIdentifiers.product_id(evidence),
      ScoreTermIdentifiers.payload_id(evidence),
      ScoreTermIdentifiers.instrument_id(evidence)
    ]
    |> Enum.any?(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  defp evidence(row) do
    [
      row["source_activity_context"],
      row["source_observation"],
      row,
      row["replacement_activity_context"],
      row["replacement_observation"]
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      Map.merge(merged, Encoding.stringify_keys(evidence || %{}))
    end)
  end

  defp objective_id(row) do
    [
      row["objective_id"],
      row["collection_latency_objective_id"],
      row["replacement_objective_id"],
      row["replacement_collection_latency_objective_id"],
      get_in(row, ["replacement_activity_context", "objective_id"]),
      get_in(row, ["replacement_activity_context", "collection_latency_objective_id"]),
      row["source_objective_id"],
      row["source_collection_latency_objective_id"],
      get_in(row, ["source_activity_context", "objective_id"]),
      get_in(row, ["source_activity_context", "collection_latency_objective_id"])
    ]
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  defp source_activity_id(row) do
    [
      row["source_observation_activity_id"],
      row["observation_activity_id"],
      row["source_activity_id"],
      get_in(row, ["source_activity_context", "activity_id"]),
      get_in(row, ["source_activity_context", "id"]),
      get_in(row, ["replacement_activity_context", "observation_activity_id"])
    ]
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  defp downlink_activity_id(row) do
    row
    |> downlink_activity_ids()
    |> List.wrap()
    |> List.first()
  end

  defp downlink_activity_ids(row) do
    [
      row["missed_downlink_activity_ids"],
      row["missed_downlink_activity_id"],
      row["downlink_activity_ids"],
      row["downlink_activity_id"],
      row["replacement_activity_id"],
      get_in(row, ["replacement_activity_context", "downlink_activity_id"]),
      get_in(row, ["replacement_activity_context", "activity_id"])
    ]
    |> List.flatten()
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.filter(fn value -> ScalarValues.stable_id_string?(value) end)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp status(row) do
    [
      row["collection_latency_status"],
      row["latency_status"],
      row["delivery_status"],
      row["replacement_collection_latency_status"],
      row["replacement_latency_status"],
      row["replacement_delivery_status"],
      get_in(row, ["replacement_activity_context", "collection_latency_status"]),
      get_in(row, ["replacement_activity_context", "latency_status"]),
      get_in(row, ["replacement_activity_context", "delivery_status"]),
      row["source_collection_latency_status"],
      row["source_latency_status"],
      row["source_delivery_status"],
      get_in(row, ["source_activity_context", "collection_latency_status"]),
      get_in(row, ["source_activity_context", "latency_status"]),
      get_in(row, ["source_activity_context", "delivery_status"])
    ]
    |> Enum.map(fn value -> ScalarValues.normalized_status_token(value) end)
    |> Enum.find(&(is_binary(&1) and &1 != ""))
  end

  defp window_start_s(row) do
    TimelineDiffFields.first_number(row, [
      "collection_end_s",
      "collection_ends_at_s",
      "observation_end_s",
      "observation_ends_at_s",
      "replacement_collection_end_s",
      "replacement_collection_ends_at_s",
      "replacement_observation_end_s",
      "replacement_observation_ends_at_s",
      ["replacement_activity_context", "collection_end_s"],
      ["replacement_activity_context", "collection_ends_at_s"],
      ["replacement_activity_context", "observation_end_s"],
      ["replacement_activity_context", "observation_ends_at_s"],
      "source_collection_end_s",
      "source_collection_ends_at_s",
      "source_observation_end_s",
      "source_observation_ends_at_s",
      ["source_activity_context", "collection_end_s"],
      ["source_activity_context", "collection_ends_at_s"],
      ["source_activity_context", "observation_end_s"],
      ["source_activity_context", "observation_ends_at_s"]
    ]) || TimelineDiffFields.window_end_s(row)
  end

  defp deadline_s(row) do
    TimelineDiffFields.first_number(row, [
      "delivery_deadline_s",
      "deadline_s",
      "required_delivery_at_s",
      "target_delivery_at_s",
      "replacement_delivery_deadline_s",
      "replacement_deadline_s",
      "replacement_required_delivery_at_s",
      "replacement_target_delivery_at_s",
      ["replacement_activity_context", "delivery_deadline_s"],
      ["replacement_activity_context", "deadline_s"],
      ["replacement_activity_context", "required_delivery_at_s"],
      ["replacement_activity_context", "target_delivery_at_s"],
      "source_delivery_deadline_s",
      "source_deadline_s",
      "source_required_delivery_at_s",
      "source_target_delivery_at_s",
      ["source_activity_context", "delivery_deadline_s"],
      ["source_activity_context", "deadline_s"],
      ["source_activity_context", "required_delivery_at_s"],
      ["source_activity_context", "target_delivery_at_s"]
    ])
  end

  defp max_s(row) do
    TimelineDiffFields.first_number(row, [
      "max_latency_s",
      "required_latency_s",
      "target_latency_s",
      "target_delivery_latency_s",
      "latency_limit_s",
      "max_delivery_latency_s",
      "required_delivery_latency_s",
      "replacement_max_latency_s",
      "replacement_required_latency_s",
      "replacement_target_latency_s",
      "replacement_target_delivery_latency_s",
      "replacement_latency_limit_s",
      "replacement_max_delivery_latency_s",
      "replacement_required_delivery_latency_s",
      ["replacement_activity_context", "max_latency_s"],
      ["replacement_activity_context", "required_latency_s"],
      ["replacement_activity_context", "target_latency_s"],
      ["replacement_activity_context", "target_delivery_latency_s"],
      ["replacement_activity_context", "latency_limit_s"],
      ["replacement_activity_context", "max_delivery_latency_s"],
      ["replacement_activity_context", "required_delivery_latency_s"],
      "source_max_latency_s",
      "source_required_latency_s",
      "source_target_latency_s",
      "source_target_delivery_latency_s",
      "source_latency_limit_s",
      "source_max_delivery_latency_s",
      "source_required_delivery_latency_s",
      ["source_activity_context", "max_latency_s"],
      ["source_activity_context", "required_latency_s"],
      ["source_activity_context", "target_latency_s"],
      ["source_activity_context", "target_delivery_latency_s"],
      ["source_activity_context", "latency_limit_s"],
      ["source_activity_context", "max_delivery_latency_s"],
      ["source_activity_context", "required_delivery_latency_s"]
    ])
  end

  defp planned_s(row) do
    TimelineDiffFields.first_number(row, [
      "planned_latency_s",
      "actual_latency_s",
      "delivery_latency_s",
      "planned_delivery_latency_s",
      "actual_delivery_latency_s",
      "replacement_planned_latency_s",
      "replacement_actual_latency_s",
      "replacement_delivery_latency_s",
      "replacement_planned_delivery_latency_s",
      "replacement_actual_delivery_latency_s",
      ["replacement_activity_context", "planned_latency_s"],
      ["replacement_activity_context", "actual_latency_s"],
      ["replacement_activity_context", "delivery_latency_s"],
      ["replacement_activity_context", "planned_delivery_latency_s"],
      ["replacement_activity_context", "actual_delivery_latency_s"],
      "source_planned_latency_s",
      "source_actual_latency_s",
      "source_delivery_latency_s",
      "source_planned_delivery_latency_s",
      "source_actual_delivery_latency_s",
      ["source_activity_context", "planned_latency_s"],
      ["source_activity_context", "actual_latency_s"],
      ["source_activity_context", "delivery_latency_s"],
      ["source_activity_context", "planned_delivery_latency_s"],
      ["source_activity_context", "actual_delivery_latency_s"]
    ])
  end

  defp gap_s(row) do
    explicit = explicit_s(row)

    case {explicit, planned_s(row), max_s(row)} do
      {value, _planned, _max} when is_number(value) ->
        value

      {_missing, planned, max_latency_s} when is_number(planned) and is_number(max_latency_s) ->
        max(planned - max_latency_s, 0.0)

      _other ->
        nil
    end
  end

  defp explicit_s(row) do
    TimelineDiffFields.first_number(row, [
      "collection_latency_gap_s",
      "latency_gap_s",
      "delivery_latency_gap_s",
      "collection_latency_shortfall_s",
      "late_delivery_s",
      "replacement_collection_latency_gap_s",
      "replacement_latency_gap_s",
      "replacement_delivery_latency_gap_s",
      "replacement_collection_latency_shortfall_s",
      "replacement_late_delivery_s",
      ["replacement_activity_context", "collection_latency_gap_s"],
      ["replacement_activity_context", "latency_gap_s"],
      ["replacement_activity_context", "delivery_latency_gap_s"],
      ["replacement_activity_context", "collection_latency_shortfall_s"],
      ["replacement_activity_context", "late_delivery_s"],
      "source_collection_latency_gap_s",
      "source_latency_gap_s",
      "source_delivery_latency_gap_s",
      "source_collection_latency_shortfall_s",
      "source_late_delivery_s",
      ["source_activity_context", "collection_latency_gap_s"],
      ["source_activity_context", "latency_gap_s"],
      ["source_activity_context", "delivery_latency_gap_s"],
      ["source_activity_context", "collection_latency_shortfall_s"],
      ["source_activity_context", "late_delivery_s"]
    ])
  end

  defp gap?(row) do
    latency_gap = gap_s(row)
    max_latency_s = max_s(row)
    planned_latency_s = planned_s(row)
    status = status(row)

    ScalarValues.positive_number?(latency_gap) or
      (is_number(max_latency_s) and is_number(planned_latency_s) and
         planned_latency_s > max_latency_s) or
      status in ["late", "missed", "failed", "unmet", "unsatisfied", "violated", "breached"]
  end

  defp reasons(row) do
    latency_gap_s = gap_s(row)
    max_latency_s = max_s(row)
    planned_latency_s = planned_s(row)
    status = status(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_collection_latency")
    |> maybe_append_reason(
      ScalarValues.positive_number?(latency_gap_s),
      "collection_latency_gap"
    )
    |> maybe_append_reason(
      is_number(max_latency_s) and is_number(planned_latency_s) and
        planned_latency_s > max_latency_s,
      "timeline_diff_collection_latency_limit_exceeded"
    )
    |> maybe_append_reason(status not in [nil, ""], "collection_latency_status_#{status}")
    |> Enum.reverse()
  end

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, _condition, _reason), do: reasons

  def timeline_diff_changed_collection_latency_pressure_row?(row) do
    row["diff_status"] == "changed" and
      timeline_diff_changed_collection_latency_events(row, "timeline_diff") != []
  end

  def timeline_diff_changed_collection_latency_events(row, source_path) do
    if gap?(row) and
         routed?(row) do
      [timeline_diff_changed_collection_latency_event(row, source_path)]
    else
      []
    end
  end

  defp timeline_diff_changed_collection_latency_event(row, source_path) do
    evidence = evidence(row)
    max_latency_s = max_s(row)
    planned_latency_s = planned_s(row)
    latency_gap_s = gap_s(row)
    starts_at_s = window_start_s(row)

    ends_at_s =
      deadline_s(row) ||
        if(is_number(starts_at_s) and is_number(max_latency_s), do: starts_at_s + max_latency_s) ||
        TimelineDiffFields.window_end_s(row)

    %{
      "type" => "downlink_completion_gap",
      "objective_id" => objective_id(row),
      "objective_type" => "collection_latency",
      "latency_objective" => true,
      "target_id" =>
        TimelineDiffObservationFeedbackEvents.target_id(row) ||
          ScoreTermIdentifiers.primary_target_id(evidence),
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" =>
        TimelineDiffFields.ground_station_id(row) ||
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
      "required_contacts" => TimelineDiffFields.required_contacts(row),
      "planned_contacts" => TimelineDiffFields.planned_contacts(row),
      "required_downlink_mb" => TimelineDiffDownlinkFeedbackEvents.required_mb(row),
      "planned_downlink_mb" => TimelineDiffDownlinkFeedbackEvents.planned_mb(row),
      "max_latency_s" => max_latency_s,
      "planned_latency_s" => planned_latency_s,
      "latency_gap_s" => latency_gap_s,
      "source_activity_id" => source_activity_id(row),
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "missed_downlink_activity_id" => downlink_activity_id(row),
      "missed_downlink_activity_ids" => downlink_activity_ids(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "contact_result" => TimelineDiffContactFeedbackEvents.result(row),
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
      "derivation_reasons" => reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" =>
        source_activity_id(row) ||
          ScoreTermIdentifiers.collection_id(evidence) ||
          TimelineDiffObservationFeedbackEvents.target_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
