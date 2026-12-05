defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyFields do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers
  alias OrbitalDynamics.CampaignPlanner.ScoreTermPressureBranches
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyTimingFields

  def gap?(row) do
    TimelineDiffCollectionLatencyTimingFields.gap?(row)
  end

  def routed?(row) do
    evidence = evidence(row)

    [
      source_activity_id(row),
      TimelineDiffObservationFeedbackEvents.target_id(row),
      ScoreTermPressureBranches.primary_target_id(evidence),
      TimelineDiffActivityFields.ground_station_id(row),
      ScoreTermIdentifiers.station_id(evidence),
      ScoreTermIdentifiers.collection_id(evidence),
      ScoreTermIdentifiers.product_id(evidence),
      ScoreTermIdentifiers.payload_id(evidence),
      ScoreTermIdentifiers.instrument_id(evidence)
    ]
    |> Enum.any?(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  def evidence(row) do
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

  def max_s(row) do
    TimelineDiffCollectionLatencyTimingFields.max_s(row)
  end

  def planned_s(row) do
    TimelineDiffCollectionLatencyTimingFields.planned_s(row)
  end

  def gap_s(row) do
    TimelineDiffCollectionLatencyTimingFields.gap_s(row)
  end

  def status(row) do
    TimelineDiffCollectionLatencyTimingFields.status(row)
  end

  def window_start_s(row) do
    TimelineDiffCollectionLatencyTimingFields.window_start_s(row)
  end

  def deadline_s(row) do
    TimelineDiffCollectionLatencyTimingFields.deadline_s(row)
  end

  def objective_id(row) do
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

  def source_activity_id(row) do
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

  def downlink_activity_id(row) do
    row
    |> downlink_activity_ids()
    |> List.wrap()
    |> List.first()
  end

  def downlink_activity_ids(row) do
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

  def reasons(row) do
    TimelineDiffCollectionLatencyTimingFields.reasons(row)
  end
end
